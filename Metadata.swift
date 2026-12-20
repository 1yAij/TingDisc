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
struct Credit:Codable {let title:String;let artist:String}
struct Album:Codable {
    let id:String, release:String,title:String,artist:String,year:String
    let tracks:[Credit]
    static func parse(_ data:Data,key:DiscKey)->Album? {
        typealias Record=[String:Any]
        func credit(_ obj:Record)->String {
            let a=obj["artist-credit"] as? [Record] ?? []
            return a.map{($0["name"] as? String ?? "")+($0["joinphrase"] as? String ?? "")}.joined()
        }
        guard let root=try? JSONSerialization.jsonObject(with:data) as? Record,
              root["id"] as? String==key.id,root["offsets"] as? [Int]==key.offsets,
              root["sectors"] as? Int==key.end,
              let releases=root["releases"] as? [Record] else{return nil}
        var matches=[Album]()
        for r in releases {
            guard let name=r["title"] as? String,let rid=r["id"] as? String,UUID(uuidString:rid) != nil,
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
                matches.append(Album(id:key.id,release:rid,title:name,artist:credit(r),year:String((r["date"] as? String ?? "").prefix(4)),tracks:trackList))
            }
        }
        guard let first=matches.first,matches.allSatisfy({$0.artist==first.artist && $0.title==first.title}) else{return nil}
        return first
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
    static func save(_ data:Data,to url:URL){
        try? FileManager.default.createDirectory(at:base,withIntermediateDirectories:true)
        try? data.write(to:url,options:.atomic)
    }
    static func fetch(_ address:String,limit:Int) async throws ->Data {
        try Task.checkCancellation()
        var request=URLRequest(url:URL(string:address)!,timeoutInterval:14)
        request.setValue("TingDisc/2.2 (https://github.com/1yAij/TingDisc)",forHTTPHeaderField:"User-Agent")
        let session=URLSession(configuration:.ephemeral)
        defer{session.invalidateAndCancel()}
        let (data,resp)=try await session.data(for:request)
        try Task.checkCancellation()
        guard let http=resp as? HTTPURLResponse,http.statusCode==200,data.count<=limit else{throw URLError(.badServerResponse)}
        return data
    }
    static func album(_ key:DiscKey) async throws ->Album? {
        let response=try await fetch("https://musicbrainz.org/ws/2/discid/\(key.id)?inc=recordings+artist-credits&fmt=json",limit:8000000)
        guard let a=Album.parse(response,key:key) else{return nil}
        save(try JSONEncoder().encode(a),to:path(key,"json"))
        return a
    }
    static func artwork(_ key:DiscKey,album:Album) async throws ->Data {
        let data=try await fetch("https://coverartarchive.org/release/\(album.release)/front-500",limit:4000000)
        guard let source=CGImageSourceCreateWithData(data as CFData,nil),CGImageSourceGetCount(source)>0 else{throw URLError(.cannotDecodeContentData)}
        save(data,to:path(key,"art"));return data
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
