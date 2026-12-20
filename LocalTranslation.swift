import Foundation
import NaturalLanguage
import Translation
import CryptoKit

enum TranslationFailure:Error {
    case unavailable, missingLanguages, empty
    var hint:String {
        switch self {
        case .unavailable:return "需 macOS 26 或更新版本"
        case .missingLanguages:return "请下载英语和简体中文"
        case .empty:return "暂无可用译文"
        }
    }
}

struct LocalTranslation {
    static let english=Locale.Language(identifier:"en-US")
    static let chinese=Locale.Language(identifier:"zh-Hans")
    // Keep the raw lyric cache untouched. Only translated phrases live here.
    struct Cache {
        let base:URL
        init(_ parent:URL) {base=parent.appendingPathComponent("zh-Hans-v1",isDirectory:true)}
        func url(_ key:LyricKey)->URL{base.appendingPathComponent(key.filename+".json")}
        func read(_ url:URL)->[String:String] {
            guard let d=try? Data(contentsOf:url) else{return [:]}
            return (try? JSONDecoder().decode([String:String].self,from:d)) ?? [:]
        }
        func write(_ entries:[String:String],to file:URL)throws{
            try FileManager.default.createDirectory(at:base,withIntermediateDirectories:true)
            try JSONEncoder().encode(entries).write(to:file,options:.atomic)
        }
    }
    static func hash(_ line:String)->String{
        SHA256.hash(data:Data(line.utf8)).map{String(format:"%02x",$0)}.joined()
    }
    static func hasHan(_ s:String)->Bool {
        s.unicodeScalars.contains{(0x3400...0x9fff).contains($0.value) || (0x20000...0x2fa1f).contains($0.value)}
    }
    static func needs(_ line:Line)->Bool {
        guard (line.translation ?? "").isEmpty,!hasHan(line.text) else{return false}
        return line.text.unicodeScalars.contains{(65...90).contains($0.value) || (97...122).contains($0.value)}
    }
    static func isEnglish(_ s:Sheet)->Bool{
        let sample=s.lines.prefix(80).map(\.text).joined(separator:"\n")
        let recognizer=NLLanguageRecognizer()
        recognizer.processString(sample)
        let probabilities=recognizer.languageHypotheses(withMaximum:3)
        if recognizer.dominantLanguage == .english || (probabilities[.english] ?? 0)>0.34{return true}
        // Repeated hooks and vocalizations can dominate the language classifier.
        let common=Set("the for is of you your they be in now to with it my that she he this what like are was and not but on don can know want when".split(separator:" "))
        let terms=sample.lowercased().split(whereSeparator:{!$0.isLetter})
        let hits=terms.filter{common.contains($0)}
        return Set(hits).count>=5 && hits.count*10>=terms.count
    }
    static func overlay(_ original:Sheet,using cached:[String:String])->Sheet {
        var out=original
        for i in original.lines.indices where needs(original.lines[i]) {
            if let zh=cached[hash(original.lines[i].text)],!zh.isEmpty {
                out.lines[i].translation=zh
            }
        }
        return out
    }
    static func unique(_ lines:[Line])->[String]{
        var seen=Set<String>()
        return lines.filter(needs).map(\.text).filter{seen.insert($0).inserted}
    }
    @available(macOS 26.0,*)
    static func session() async throws->TranslationSession{
        if #available(macOS 26.4,*) {
            let installed=await LanguageAvailability(preferredStrategy:.lowLatency).status(from:english,to:chinese)
            if installed == .installed {
                return TranslationSession(installedSource:english,target:chinese,preferredStrategy:.lowLatency)
            }
            if await LanguageAvailability(preferredStrategy:.highFidelity).status(from:english,to:chinese) == .installed {
                return TranslationSession(installedSource:english,target:chinese,preferredStrategy:.highFidelity)
            }
            throw TranslationFailure.missingLanguages
        }
        guard await LanguageAvailability().status(from:english,to:chinese) == .installed else{throw TranslationFailure.missingLanguages}
        return TranslationSession(installedSource:english,target:chinese)
    }
    @available(macOS 26.0,*)
    static func batch(_ texts:[String],session:TranslationSession) async throws->[String:String]{
        try Task.checkCancellation()
        let requests=texts.enumerated().map{TranslationSession.Request(sourceText:$0.element,clientIdentifier:String($0.offset))}
        var results=[String:String]()
        do{
            for try await response in session.translate(batch:requests){
                try Task.checkCancellation()
                guard let id=response.clientIdentifier,let index=Int(id),texts.indices.contains(index) else{continue}
                let zh=response.targetText.trimmingCharacters(in:.whitespacesAndNewlines)
                if hasHan(zh){results[hash(texts[index])]=zh}
            }
        }catch{
            try Task.checkCancellation()
            if texts.count==1{throw error}
            for text in texts where results[hash(text)]==nil {
                try Task.checkCancellation()
                if let answer=try? await session.translate(text),hasHan(answer.targetText){
                    results[hash(text)]=answer.targetText
                }
            }
        }
        return results
    }
    static func translate(_ sheet:Sheet,starting seed:[String:String],prioritize index:Int,
                          update:@escaping @MainActor ([String:String],Int,Int)->Void) async throws {
        guard #available(macOS 26.0,*) else{throw TranslationFailure.unavailable}
        let missing=overlay(sheet,using:seed)
        let anchor=max(0,min(missing.lines.count,index))
        let texts=unique(Array(missing.lines.dropFirst(anchor))+Array(missing.lines.prefix(anchor)))
        guard !texts.isEmpty else{return}
        let session=try await session()
        var result=seed
        for start in stride(from:0,to:texts.count,by:12){
            let end=min(start+12,texts.count)
            let changes=try await batch(Array(texts[start..<end]),session:session)
            try Task.checkCancellation()
            result.merge(changes){_,new in new}
            await update(result,end,texts.count)
        }
        if result.isEmpty{throw TranslationFailure.empty}
    }
}
