import Foundation
import AppKit
import CryptoKit

struct LyricKey:Equatable {
    let disc:String,track:Int,title:String,artist:String,album:String
    let seconds:Double
    var filename:String{
        SHA256.hash(data:Data("\(disc)/\(track)/\(title)/\(Int(seconds*100))".utf8)).map{String(format:"%02x",$0)}.joined()
    }
    var primary:String{
        let s=artist.replacingOccurrences(of:#"(?i)\s+(feat\.?|featuring|ft\.)\s+.*$"#,with:"",options:.regularExpression)
        return s.trimmingCharacters(in:.whitespacesAndNewlines)
    }
    func url(broad:Bool=false)->String?{
        var c=URLComponents(string:"https://lrclib.net/api/search")
        if broad{
            let name=primary.components(separatedBy:",").first ?? primary
            c?.queryItems=[URLQueryItem(name:"q",value:name+" "+album+" "+title)]
        }else{
            c?.queryItems=[URLQueryItem(name:"artist_name",value:primary),URLQueryItem(name:"track_name",value:title)]
        }
        return c?.url?.absoluteString.replacingOccurrences(of:"+",with:"%2B")
    }
}
struct Line:Codable,Equatable,Identifiable {
    let id:Int
    let time:Double
    let text:String
    var translation:String?
}
struct Sheet:Codable,Equatable {
    var lines:[Line]
    let timed:Bool
    let source:String
    var bilingual:Bool{lines.contains{$0.translation != nil}}
    func position(at seconds:Double)->Int? {
        guard timed,seconds.isFinite else{return nil}
        var lo=0,hi=lines.count
        while lo<hi{
            let mid=(lo+hi)/2
            if lines[mid].time<=seconds{lo=mid+1}else{hi=mid}
        }
        return lo==0 ? nil:lo-1
    }
    static let timeTag=try! NSRegularExpression(pattern:#"\[(\d{1,3}):([0-5]\d)(?:[.:](\d{1,3}))?\]"#)
    static let shiftTag=try! NSRegularExpression(pattern:#"(?i)\[offset:\s*([+-]?\d{1,7})\s*\]"#)
    static func parse(_ value:String,source:String,duration:Double)->Sheet?{
        guard value.utf8.count<=350000 else{return nil}
        var shift=0
        if let m=shiftTag.firstMatch(in:value,range:NSRange(value.startIndex...,in:value)),let r=Range(m.range(at:1),in:value){shift=Int(value[r]) ?? 0}
        var byTime=[Int:[String]]()
        var plain=[String]()
        var sawTag=false
        for part in value.split(whereSeparator:{$0.isNewline}).prefix(4000){
            let raw=String(part).trimmingCharacters(in:.whitespacesAndNewlines)
            let range=NSRange(raw.startIndex...,in:raw)
            let tags=timeTag.matches(in:raw,range:range)
            guard !tags.isEmpty else{
                if !raw.isEmpty && !raw.hasPrefix("[offset:"){plain.append(raw)}
                continue
            }
            sawTag=true
            let phrase=timeTag.stringByReplacingMatches(in:raw,range:range,withTemplate:"").trimmingCharacters(in:.whitespacesAndNewlines)
            guard !phrase.isEmpty else{continue}
            for t in tags.prefix(100) {
                func extract(_ i:Int)->String{
                    guard let r=Range(t.range(at:i),in:raw) else{return ""}
                    return String(raw[r])
                }
                let fraction=Int((extract(3)+"000").prefix(3)) ?? 0
                let ms=max(0,((Int(extract(1)) ?? 0)*60+(Int(extract(2)) ?? 0))*1000+fraction-shift)
                guard Double(ms)<duration*1000 else{continue}
                if byTime[ms,default:[]].count<3 && !(byTime[ms] ?? []).contains(phrase) {byTime[ms,default:[]].append(phrase)}
            }
        }
        if byTime.isEmpty {
            guard !sawTag,!plain.isEmpty else{return nil}
            return Sheet(lines:plain.prefix(1500).enumerated().map{Line(id:$0.offset,time:0,text:$0.element)},timed:false,source:source)
        }
        var lines=[Line]()
        for ms in byTime.keys.sorted().prefix(1500) {
            guard let words=byTime[ms],let first=words.first else{continue}
            let extra=words.dropFirst().joined(separator:" · ")
            lines.append(Line(id:lines.count,time:Double(ms)/1000,text:first,translation:extra.isEmpty ? nil:extra))
        }
        return Sheet(lines:lines,timed:true,source:source)
    }
    mutating func merge(_ translation:Sheet)->Int {
        guard timed && translation.timed else{return 0}
        var joined=0
        for t in translation.lines{
            guard let i=position(at:t.time+0.25),abs(lines[i].time-t.time)<=0.25,t.text != lines[i].text else{continue}
            lines[i].translation=t.text;joined+=1
        }
        return joined
    }
}
enum LyricsAPI {
    struct Match:Decodable{
        let id:Int
        let name:String?
        let trackName:String?
        let artistName:String
        let albumName:String?
        let duration:Double?
        let syncedLyrics:String?
        let plainLyrics:String?
        let translatedLyrics:String?
    }
    static func clean(_ s:String)->String {
        String(s.folding(options:[.caseInsensitive,.diacriticInsensitive,.widthInsensitive],locale:Locale(identifier:"en_US_POSIX")).unicodeScalars.filter{CharacterSet.alphanumerics.contains($0)})
    }
    static func baseTitle(_ title:String)->String{
        clean(title.replacingOccurrences(of:#"(?i)\s*[\[(]?\s*\b(feat\.?|ft\.?|featuring)\s+.*$"#,with:"",options:.regularExpression))
    }
    static func choose(_ data:Data,key:LyricKey)->Sheet?{
        guard let array=try? JSONSerialization.jsonObject(with:data) as? [[String:Any]] else{return nil}
        let title=baseTitle(key.title),artist=clean(key.primary),album=clean(key.album)
        guard !title.isEmpty,!artist.isEmpty else{return nil}
        var ranked=[(Double,Match)]()
        for row in array.prefix(80) {
            guard let bytes=try? JSONSerialization.data(withJSONObject:row),
                  let r=try? JSONDecoder().decode(Match.self,from:bytes),let duration=r.duration,
                  abs(duration-key.seconds)<=2.0,
                  baseTitle(r.trackName ?? r.name ?? "")==title else{continue}
            let a=clean(r.artistName)
            let short=clean(key.primary.components(separatedBy:",").first ?? "")
            let shortened=short != artist && a==short && short.count>=4 && clean(r.albumName ?? "")==album && abs(duration-key.seconds)<1.1
            guard a==artist || a==clean(key.artist) || a.hasPrefix(artist+"feat") || shortened else{continue}
            let release=clean(r.albumName ?? "")
            guard release==album || (release.hasPrefix(album) && !album.isEmpty && !release.contains("live")) else{continue}
            let score=abs(duration-key.seconds)+(release==album ? 0.0:2.0)+(shortened ? 1.0:0.0)
            ranked.append((score,r))
        }
        var fallback:Sheet?
        var best:Sheet?
        var bestScore=Double.infinity
        for (difference,r) in ranked.sorted(by:{$0.0<$1.0}) {
            let source="LRCLIB · #\(r.id)"
            if let synced=r.syncedLyrics,var sheet=Sheet.parse(synced,source:source,duration:key.seconds),sheet.timed {
                if let extra=r.translatedLyrics,let translation=Sheet.parse(extra,source:source,duration:key.seconds){_ = sheet.merge(translation)}
                let last=sheet.lines.last?.time ?? 0
                let ratio=last/max(1,key.seconds)
                let score=difference+max(0,0.90-ratio)*18.0
                if score<bestScore{bestScore=score;best=sheet}
            }
            if fallback==nil,let text=r.plainLyrics{fallback=Sheet.parse(text,source:source,duration:key.seconds)}
        }
        return best ?? fallback
    }
    static func lookup(_ key:LyricKey,onRetry:Catalog.RetryNotice?=nil) async throws->Sheet?{
        guard let url=key.url() else{return nil}
        let data=try await Catalog.fetch(url,limit:6000000,onRetry:onRetry)
        try Task.checkCancellation()
        let match=choose(data,key:key)
        if match?.timed==true{return match}
        if let second=key.url(broad:true) {
            try await Task.sleep(nanoseconds:1_000_000_000)
            do {
                let response=try await Catalog.fetch(second,limit:6000000,onRetry:onRetry)
                if let alt=choose(response,key:key){return alt}
            } catch {
                try Task.checkCancellation()
                if match==nil{throw error}
            }
        }
        return match
    }
}
final class Lyrics:ObservableObject {
    @Published var sheet:Sheet?
    @Published var state="等待唱片信息"
    @Published var loading=false
    @Published var showing=UserDefaults.standard.object(forKey:"showLyrics") as? Bool ?? true {
        didSet{UserDefaults.standard.set(showing,forKey:"showLyrics")}
    }
    @Published var bilingual=UserDefaults.standard.object(forKey:"bilingual") as? Bool ?? true {
        didSet{UserDefaults.standard.set(bilingual,forKey:"bilingual")}
    }
    @Published var autoChinese=UserDefaults.standard.object(forKey:"autoChinese") as? Bool ?? true
    @Published var translationState=""
    @Published var translating=false
    @Published var translated=false
    @Published var recordView=UserDefaults.standard.bool(forKey:"recordView"){
        didSet{UserDefaults.standard.set(recordView,forKey:"recordView")}
    }
    var playingTime:()->Double={0}
    private var translationJob:Task<Void,Never>?
    private var translationID=0
    private var original:Sheet?
    func setAutomatic(_ enabled:Bool){
        autoChinese=enabled
        UserDefaults.standard.set(enabled,forKey:"autoChinese")
        if enabled{bilingual=true}
        translateIfNeeded()
    }
    private func cancelTranslation(){
        translationID+=1;translationJob?.cancel();translationJob=nil
        translating=false;translated=false;translationState=""
    }
    private func present(_ value:Sheet){
        original=value
        revision+=1
        translateIfNeeded()
    }
    func translateIfNeeded(force:Bool=false){
        cancelTranslation()
        guard let key=activeKey,let raw=original else{return}
        sheet=raw
        guard autoChinese || force else{return}
        let cache=LocalTranslation.Cache(base),url=cache.url(key)
        let seed=cache.read(url)
        if !seed.isEmpty{
            let combined=LocalTranslation.overlay(raw,using:seed)
            sheet=combined
            translated=combined != raw
        }
        guard let visible=sheet,visible.lines.contains(where:LocalTranslation.needs) else{return}
        guard force || LocalTranslation.isEnglish(raw) else{return}
        let token=translationID
        let first=raw.position(at:playingTime()-offset) ?? 0
        translating=true;translationState="正在翻译"
        translationJob=Task { @MainActor [weak self] in
            do {
                try await Task.sleep(nanoseconds:220_000_000)
                try await LocalTranslation.translate(raw,starting:seed,prioritize:first){ [weak self] entries,done,total in
                    guard let self,token==self.translationID,!Task.isCancelled else{return}
                    self.sheet=LocalTranslation.overlay(raw,using:entries)
                    self.translated=self.sheet != raw
                    self.translationState="翻译 "+String(done)+"/"+String(total)
                    do{try cache.write(entries,to:url)}catch{self.error="译文已显示，但未能写入缓存。"}
                }
                guard let self,token==self.translationID,!Task.isCancelled else{return}
                self.translating=false;self.translationState=""
            }catch{
                guard let self,token==self.translationID,!Task.isCancelled else{return}
                self.translating=false
                self.translationState=(error as? TranslationFailure)?.hint ?? "翻译暂不可用"
            }
        }
    }
    @Published var full=false
    @Published var floating=false
    @Published var offset=0.0
    @Published var error=""
    @Published var revision=0
    private var activeKey:LyricKey?
    private var job:Task<Void,Never>?
    private var serial=0
    let base:URL
    init(base:URL=FileManager.default.urls(for:.cachesDirectory,in:.userDomainMask)[0].appendingPathComponent("local.tingdisc.player/Lyrics",isDirectory:true)){self.base=base}
    func path(_ key:LyricKey)->URL{base.appendingPathComponent(key.filename+".json")}
    func save(_ s:Sheet,_ key:LyricKey){
        do{
            try FileManager.default.createDirectory(at:base,withIntermediateDirectories:true)
            try JSONEncoder().encode(s).write(to:path(key),options:.atomic)
        }catch{self.error="未能保存歌词缓存。"}
    }
    func adjust(_ delta:Double?){
        guard let key=activeKey else{return}
        offset=delta.map{min(10,max(-10,((offset+$0)*10).rounded()/10))} ?? 0
        UserDefaults.standard.set(offset,forKey:"offset."+key.filename)
    }
    func load(_ key:LyricKey?,offline:Bool,retry:Bool=false){
        serial+=1;let id=serial
        job?.cancel();cancelTranslation();loading=false
        activeKey=key
        if !retry {original=nil;sheet=nil;revision+=1}
        guard let key else{state="等待唱片信息";return}
        offset=UserDefaults.standard.double(forKey:"offset."+key.filename)
        if !retry,let d=try? Data(contentsOf:path(key)),let s=try? JSONDecoder().decode(Sheet.self,from:d),!s.lines.isEmpty{
            present(s);state="本机缓存";return
        }
        if offline{state="离线模式下没有这首歌的缓存";return}
        guard !key.artist.isEmpty,!key.title.isEmpty else{state="缺少曲目信息，可以导入 LRC";return}
        state="正在匹配歌词…";loading=true
        job=Task{ @MainActor [weak self] in
            do {
                try await Task.sleep(nanoseconds:450_000_000)
                let match=try await LyricsAPI.lookup(key){ [weak self] attempt in
                    guard let self,self.serial==id,!Task.isCancelled else{return}
                    self.state="正在重试歌词查询 \(attempt)/2"
                }
                guard let self,self.serial==id,!Task.isCancelled else{return}
                self.loading=false
                if let s=match {
                    self.present(s);self.state="已匹配"
                    self.save(s,key)
                }else{self.state="没找到与这条音轨匹配的歌词"}
            }catch{
                guard let self,self.serial==id,!Task.isCancelled else{return}
                self.loading=false;self.state="暂时连不上歌词库，请稍后重试"
            }
        }
    }
    func attach(_ data:Data,translation:Bool,for key:LyricKey){
        guard key==activeKey else{error="曲目已切换，请重新选择文件。";return}
        guard data.count<350000,let raw=String(data:data,encoding:.utf8),let sheet=Sheet.parse(raw,source:"本地 LRC",duration:key.seconds),sheet.timed else{
            error="请选择带时间轴的 UTF-8 LRC 文件。";return
        }
        var result=sheet
        if translation{
            guard var original=self.original,original.merge(sheet)>0 else{error="没有匹配的时间戳，请确认译文属于当前版本。";return}
            result=original
        }
        job?.cancel();serial+=1;loading=false
        present(result);save(result,key);state="已导入"
    }
}
