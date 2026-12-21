import Foundation
import CryptoKit
import AppKit

struct DiscKey:Equatable {
    let id:String
    let offsets:[Int]
    let end:Int
    init?(_ data:Data, count:Int) {
        // macOS TOC includes the 150-sector lead-in. Never read audio to identify a disc.
        guard (1...99).contains(count),
              let root=try? PropertyListSerialization.propertyList(from:data,format:nil) as? [String:Any],
              let sessions=root["Sessions"] as? [[String:Any]],sessions.count==1,
              let s=sessions.first,let tracks=s["Track Array"] as? [[String:Any]],
              let lead=s["Leadout Block"] as? Int,tracks.count==count else{return nil}
        var starts=[Int]()
        for (i,t) in tracks.enumerated() {
            guard t["Data"] as? Bool == false,t["Point"] as? Int == i+1,
                  let n=t["Start Block"] as? Int,n>(starts.last ?? -1),n<lead else{return nil}
            starts.append(n)
        }
        offsets=starts;end=lead
        var hex=String(format:"01%02X%08X",count,lead)
        for i in 0..<99 {hex+=String(format:"%08X",i<count ? starts[i]:0)}
        id=Data(Insecure.SHA1.hash(data:Data(hex.utf8))).base64EncodedString()
            .replacingOccurrences(of:"+",with:".").replacingOccurrences(of:"/",with:"_").replacingOccurrences(of:"=",with:"-")
    }
    static func read(_ root:URL, count:Int)->DiscKey? {
        let url=root.appendingPathComponent(".TOC.plist")
        guard let data=try? Data(contentsOf:url) else{return nil}
        return DiscKey(data,count:count)
    }
}
struct Credit:Codable,Equatable {let title:String;let artist:String}
struct Editions:Codable {
    let options:[Album]
    let automatic:Album?

    func selected(_ release:String?)->Album? {
        guard let release else{return automatic}
        return options.first{$0.release==release}
    }
    func valid(for key:DiscKey)->Bool {
        guard !options.isEmpty,Set(options.map(\.release)).count==options.count else{return false}
        if let automatic,!options.contains(where:{$0.release==automatic.release}){return false}
        return (options + [automatic].compactMap{$0}).allSatisfy{
            $0.id==key.id && UUID(uuidString:$0.release) != nil && $0.tracks.count==key.offsets.count
        }
    }
}

struct Album:Codable,Equatable {
    let id:String, release:String
    var title:String
    let artist:String,year:String
    let tracks:[Credit]
    // Absent in v2.2 caches. The reference release supplies artwork, not a pressing ID.
    var matchedReleases:Int? = nil
    var country:String?, barcode:String?, note:String?, groupTitle:String?
    var details:String {
        let region=country=="XW" ? "全球" : country
        let fields:[String?]=[year,region,barcode,note]
        return fields.compactMap{$0}.filter{!$0.isEmpty}.joined(separator:" · ")
    }
    var matchSummary:String {
        (matchedReleases ?? 1)>1 ? "多版本 · 曲目一致" : "MusicBrainz · 已匹配"
    }
    // Disc IDs identify a layout. Require stronger evidence before reconciling editions.
    private struct Candidate:Equatable {
        let album:Album
        let recordings:[UUID?]
        let front:Bool
        let group:UUID?
        let official:Bool
        var priority:Int {
            (official ? 4 : 0) + (front ? 2 : 0) + (album.title==album.groupTitle ? 1 : 0)
        }
        let artistIDs:[UUID?]
        var baseTitle:String {
            album.title.replacingOccurrences(
                of:#"(?i)\s+(?:\((?:deluxe|special|expanded)(?: edition)?\)|\[(?:deluxe|special|expanded)(?: edition)?\])$"#,
                with:"",options:.regularExpression)
        }
    }
    private static func resolve(_ matches:[Candidate])->Album? {
        guard let first=matches.first else{return nil}
        if matches.count==1{return first.album}
        func folded(_ value:String)->String {
            value.split(whereSeparator:{$0.isWhitespace}).joined(separator:" ").lowercased()
        }
        let name=folded(first.baseTitle),artist=folded(first.album.artist)
        guard !name.isEmpty,!artist.isEmpty else{return nil}
        var knownArtists=[Int:UUID](),knownTracks=[Int:UUID]()
        let sameGroup=first.group != nil && matches.allSatisfy{$0.group==first.group}
        let best=first
        var sharedTitle=first.album.title
        for option in matches {
            guard (sameGroup || folded(option.baseTitle)==name),folded(option.album.artist)==artist else{return nil}
            for (i,id) in option.artistIDs.enumerated() {
                if let id {
                    if let known=knownArtists[i],known != id{return nil}
                    knownArtists[i]=id
                }
            }
            for (i,id) in option.recordings.enumerated() {
                if let id {
                    if let known=knownTracks[i],known != id{return nil}
                    knownTracks[i]=id
                }
            }
            if option.album.title.count < sharedTitle.count {sharedTitle=option.album.title}
        }
        let distinctTitles=Set(matches.map{folded($0.album.title)}).count>1
        if distinctTitles {
            // Never infer an edition match from durations or a stripped title alone.
            guard matches.allSatisfy({!$0.recordings.contains(nil)}) else{return nil}
        } else if matches.contains(where:{$0.recordings.contains(nil)}) {
            // Without complete recording IDs, require the same ordered titles and credits.
            guard matches.allSatisfy({ candidate in
                zip(candidate.album.tracks,first.album.tracks).allSatisfy {
                    folded($0.title)==folded($1.title) && folded($0.artist)==folded($1.artist)
                }
            }) else{return nil}
        }
        // Keep the catalog title useful for lyrics and prefer a release with front art.
        var selected=best.album
        if distinctTitles {
            let common=sameGroup ? selected.groupTitle : nil
            selected.title=common.flatMap{$0.isEmpty ? nil : $0} ?? sharedTitle
        }
        selected.matchedReleases=matches.count
        return selected
    }
    static func parse(_ data:Data,key:DiscKey)->Album? { editions(data,key:key)?.automatic }
    static func editions(_ data:Data,key:DiscKey)->Editions? {
        typealias Record=[String:Any]
        func credit(_ obj:Record)->String {
            let a=obj["artist-credit"] as? [Record] ?? []
            return a.map{($0["name"] as? String ?? "")+($0["joinphrase"] as? String ?? "")}.joined()
        }
        guard let root=try? JSONSerialization.jsonObject(with:data) as? Record,
              root["id"] as? String==key.id,root["offsets"] as? [Int]==key.offsets,
              root["sectors"] as? Int==key.end,
              let releases=root["releases"] as? [Record] else{return nil}
        var matches=[Candidate]()
        for r in releases {
            guard let name=r["title"] as? String,!name.isEmpty,let rid=r["id"] as? String,UUID(uuidString:rid) != nil,
                  let media=r["media"] as? [Record] else{continue}
            for m in media {
                guard let discs=m["discs"] as? [Record],discs.contains(where:{$0["id"] as? String==key.id}),
                      let titles=m["tracks"] as? [Record],titles.count==key.offsets.count else{continue}
                var trackList=[Credit]()
                for (i,t) in titles.enumerated() {
                    guard let title=t["title"] as? String,!title.isEmpty,t["position"] as? Int == i+1 else{break}
                    var artist=credit(t)
                    if artist.isEmpty,let rec=t["recording"] as? Record{artist=credit(rec)}
                    trackList.append(Credit(title:title,artist:artist.isEmpty ? credit(r):artist))
                }
                guard trackList.count==titles.count else{continue}
                let group=r["release-group"] as? Record
                let groupID=UUID(uuidString:group?["id"] as? String ?? "")
                var album=Album(id:key.id,release:rid,title:name,artist:credit(r),year:String((r["date"] as? String ?? "").prefix(4)),tracks:trackList)
                album.country=r["country"] as? String
                album.barcode=r["barcode"] as? String
                album.note=r["disambiguation"] as? String
                if groupID != nil {album.groupTitle=group?["title"] as? String}
                let ids=titles.map{ UUID(uuidString:($0["recording"] as? Record)?["id"] as? String ?? "") }
                let artists=(r["artist-credit"] as? [Record] ?? []).map{
                    UUID(uuidString:($0["artist"] as? Record)?["id"] as? String ?? "")
                }
                let front=(r["cover-art-archive"] as? Record)?["front"] as? Bool == true
                matches.append(Candidate(album:album,recordings:ids,front:front,group:groupID,official:r["status"] as? String=="Official",artistIDs:artists))
            }
        }
        // A release ID must always refer to one unambiguous set of tracks.
        var unique=[String:Candidate]()
        for match in matches {
            let id=match.album.release
            if let prior=unique[id],prior != match {return nil}
            unique[id]=match
        }
        let ordered=unique.values.sorted {
            if $0.priority != $1.priority {return $0.priority > $1.priority}
            if $0.album.title.count != $1.album.title.count {return $0.album.title.count < $1.album.title.count}
            return $0.album.release < $1.album.release
        }
        guard !ordered.isEmpty else{return nil}
        return Editions(options:ordered.map(\.album),automatic:resolve(ordered))
    }
}

enum Catalog {
    static let base=FileManager.default.urls(for:.cachesDirectory,in:.userDomainMask)[0].appendingPathComponent("local.tingdisc.player/Albums",isDirectory:true)
    static func path(_ key:DiscKey,_ ext:String)->URL{base.appendingPathComponent(key.id).appendingPathExtension(ext)}
    static func cached(_ key:DiscKey)->Album? {
        guard let d=try? Data(contentsOf:path(key,"json")),let a=try? JSONDecoder().decode(Album.self,from:d),
              a.id==key.id,UUID(uuidString:a.release) != nil,a.tracks.count==key.offsets.count else{return nil}
        return a
    }
    static func cachedEditions(_ key:DiscKey)->Editions? {
        guard let data=try? Data(contentsOf:path(key,"editions")),
              let result=try? JSONDecoder().decode(Editions.self,from:data),result.valid(for:key) else{return nil}
        return result
    }
    static func artPath(_ key:DiscKey,_ album:Album)->URL {
        path(key,album.release+".art")
    }
    static func cachedArt(_ key:DiscKey,_ album:Album)->Data? {
        if let data=try? Data(contentsOf:artPath(key,album)){return data}
        // Only reuse a pre-2.3 cover for its original release.
        guard cached(key)?.release==album.release else{return nil}
        return try? Data(contentsOf:path(key,"art"))
    }
    static func save(_ data:Data,to url:URL){
        try? FileManager.default.createDirectory(at:base,withIntermediateDirectories:true)
        try? data.write(to:url,options:.atomic)
    }
    struct HTTPFailure:Error {
        let status:Int
        let retryAfter:String?
    }
    static func retryDelay(_ error:Error,attempt:Int)->Double? {
        guard (0..<2).contains(attempt) else{return nil}
        let seconds:Double=attempt==0 ? 2 : 5
        if let http=error as? HTTPFailure {
            guard [408,429,500,502,503,504].contains(http.status) else{return nil}
            if let header=http.retryAfter {
                // Do not retry earlier than requested, or block playback on a long wait.
                guard let delay=Int(header), (0...30).contains(delay) else{return nil}
                return max(seconds,Double(delay))
            }
            return seconds
        }
        guard let urlError=error as? URLError else{return nil}
        switch urlError.code {
        case .timedOut,.networkConnectionLost,.cannotFindHost,.cannotConnectToHost,
             .dnsLookupFailed,.notConnectedToInternet,.secureConnectionFailed:
            return seconds
        default:return nil
        }
    }
    typealias RetryNotice = @MainActor (Int)->Void
    static func withRetries(onRetry:RetryNotice?=nil,
                            wait:(Double) async throws->Void={try await Task.sleep(nanoseconds:UInt64($0*1e9))},
                            operation:() async throws->Data) async throws ->Data {
        var attempt=0
        while true {
            try Task.checkCancellation()
            do {
                let result=try await operation()
                try Task.checkCancellation()
                return result
            } catch {
                try Task.checkCancellation()
                guard let delay=retryDelay(error,attempt:attempt) else{throw error}
                attempt+=1
                await onRetry?(attempt)
                try await wait(delay)
            }
        }
    }
    static func fetch(_ address:String,limit:Int,onRetry:RetryNotice?=nil) async throws ->Data {
        guard let url=URL(string:address) else{throw URLError(.badURL)}
        var request=URLRequest(url:url,timeoutInterval:14)
        request.setValue("TingDisc/2.3.0 (https://github.com/1yAij/TingDisc)",forHTTPHeaderField:"User-Agent")
        let session=URLSession(configuration:.ephemeral)
        defer{session.invalidateAndCancel()}
        return try await withRetries(onRetry:onRetry) {
            let (data,resp)=try await session.data(for:request)
            guard let http=resp as? HTTPURLResponse else{throw URLError(.badServerResponse)}
            guard http.statusCode==200 else{
                throw HTTPFailure(status:http.statusCode,retryAfter:http.value(forHTTPHeaderField:"Retry-After"))
            }
            guard data.count<=limit else{throw URLError(.dataLengthExceedsMaximum)}
            return data
        }
    }
    static func editions(_ key:DiscKey,onRetry:RetryNotice?=nil) async throws ->Editions? {
        let response=try await fetch("https://musicbrainz.org/ws/2/discid/\(key.id)?inc=recordings+artist-credits+release-groups&fmt=json",limit:8000000,onRetry:onRetry)
        try Task.checkCancellation()
        return Album.editions(response,key:key)
    }
    static func artwork(_ key:DiscKey,album:Album,onRetry:RetryNotice?=nil) async throws ->Data {
        let data=try await fetch("https://coverartarchive.org/release/\(album.release)/front-500",limit:4000000,onRetry:onRetry)
        guard let source=CGImageSourceCreateWithData(data as CFData,nil),CGImageSourceGetCount(source)>0 else{throw URLError(.cannotDecodeContentData)}
        try Task.checkCancellation()
        save(data,to:artPath(key,album));return data
    }
}
extension NSImage {
    var albumColor:NSColor {
        guard let cg=cgImage(forProposedRect:nil,context:nil,hints:nil),
              let ctx=CGContext(data:nil,width:1,height:1,bitsPerComponent:8,bytesPerRow:4,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue),
              let p=ctx.data?.assumingMemoryBound(to:UInt8.self) else{return .systemIndigo}
        ctx.interpolationQuality = .high
        ctx.draw(cg,in:CGRect(x:0,y:0,width:1,height:1))
        let color=NSColor(deviceRed:CGFloat(p[0])/255,green:CGFloat(p[1])/255,blue:CGFloat(p[2])/255,alpha:1)
        return NSColor(deviceHue:color.hueComponent,saturation:max(0.38,color.saturationComponent),brightness:0.82,alpha:1)
    }
}
