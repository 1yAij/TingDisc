import Foundation

// Optional command-line job. It reads only local TingDisc JSON and never opens the drive.
@main struct WarmLyrics {
    @MainActor static func main() async throws {
        let store=Lyrics()
        let cache=LocalTranslation.Cache(store.base)
        let files=try FileManager.default.contentsOfDirectory(at:store.base,includingPropertiesForKeys:[.isRegularFileKey,.isSymbolicLinkKey])
        var pending=[(URL,Sheet)]()
        for file in files where file.pathExtension=="json" {
            let values=try file.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey])
            guard values.isRegularFile==true,values.isSymbolicLink != true,
                  let raw=try? JSONDecoder().decode(Sheet.self,from:Data(contentsOf:file)),
                  LocalTranslation.isEnglish(raw) else{continue}
            pending.append((cache.base.appendingPathComponent(file.lastPathComponent),raw))
        }
        let count=pending.count
        pending.sort{$0.1.lines.count<$1.1.lines.count}
        print("English sheets",count)
        if CommandLine.arguments.contains("--check") {return}
        guard #available(macOS 26.0,*) else{print("macOS 26 required");exit(1)}
        let session=try await LocalTranslation.session()
        var seen=[String:String]()
        var translated=0,all=0,ready=0
        for (i,(path,sheet)) in pending.enumerated(){
            var entries=cache.read(path)
            for line in sheet.lines where LocalTranslation.needs(line){
                let h=LocalTranslation.hash(line.text)
                if let known=seen[h] {entries[h]=known}
            }
            let todo=LocalTranslation.unique(LocalTranslation.overlay(sheet,using:entries).lines)
            for pos in stride(from:0,to:todo.count,by:24){
                try Task.checkCancellation()
                let chunk=Array(todo[pos..<min(pos+24,todo.count)])
                let changes=try await LocalTranslation.batch(chunk,session:session)
                entries.merge(changes){_,new in new}
                try cache.write(entries,to:path)
            }
            try cache.write(entries,to:path)
            seen.merge(entries){_,new in new}
            let result=LocalTranslation.overlay(sheet,using:cache.read(path))
            let n=result.lines.filter{$0.translation != nil}.count
            if n>0{ready+=1}
            all+=result.lines.count;translated+=n
            precondition(result.lines.map(\.time)==sheet.lines.map(\.time))
            precondition(result.lines.map(\.text)==sheet.lines.map(\.text))
            print(i+1,"of",count,n,"/",result.lines.count)
            fflush(stdout)
        }
        print("bilingual tracks",ready,"translated lines",translated,"total",all)
    }
}
