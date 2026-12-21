import AVFoundation
import Foundation

@main struct Test {
    static func wait(_ predicate: () -> Bool) {
        let deadline=Date().addingTimeInterval(9)
        while !predicate(), Date()<deadline {_ = RunLoop.main.run(mode:.default,before:Date().addingTimeInterval(0.025))}
        precondition(predicate(),"timeout")
    }
    static func silence(_ url:URL) throws {
        let f=AVAudioFormat(commonFormat:.pcmFormatInt16,sampleRate:44100,channels:2,interleaved:true)!
        var settings=f.settings
        settings[AVLinearPCMIsBigEndianKey]=true
        let out=try AVAudioFile(forWriting:url,settings:settings)
        let buf=AVAudioPCMBuffer(pcmFormat:out.processingFormat,frameCapacity:44100)!
        buf.frameLength=44100
        for ch in 0..<2 {buf.floatChannelData![ch].update(repeating:0,count:44100)}
        try out.write(from:buf)
    }
    static func testAlbum(_ k:DiscKey) throws -> Editions {
        typealias Row=[String:Any]
        let songs:[Row]=[
            ["position":1,"title":"First"],
            ["position":2,"title":"Second","artist-credit":[["name":"A","joinphrase":" feat. "],["name":"B"]]]
        ]
        let medium:Row=["discs":[["id":k.id]],"tracks":songs]
        var release:Row=["id":UUID().uuidString,"artist-credit":[["name":"A"]],"title":"Sample","media":[medium]]
        var payload:Row=["id":k.id,"sectors":k.end,"offsets":k.offsets,"releases":[release]]
        func parse() throws->Album? {
            Album.parse(try JSONSerialization.data(withJSONObject:payload),key:k)
        }
        let exact=try parse()
        precondition(exact?.tracks.first?.artist=="A" && exact?.tracks.last?.artist=="A feat. B")
        payload["offsets"]=[150,226]
        let wrong=try parse()
        precondition(wrong==nil)
        payload["offsets"]=k.offsets
        let original=release
        release["title"]="Other album"
        payload["releases"]=[original,release]
        let ambiguous=try parse()
        precondition(ambiguous==nil)
        let ids=[UUID().uuidString,UUID().uuidString]
        func edition(_ name:String,_ recordings:[String],front:Bool=false,artist:String="A")->Row {
            var rows=songs
            for (i,id) in recordings.enumerated(){rows[i]["recording"]=["id":id]}
            var disc=medium
            disc["tracks"]=rows
            return ["id":UUID().uuidString,"title":name,"artist-credit":[["name":artist]],
                    "media":[disc],"cover-art-archive":["front":front]]
        }
        let standard=edition("Sample",ids)
        let deluxe=edition("Sample (Deluxe Edition)",ids,front:true)
        for pair in [[standard,deluxe],[deluxe,standard]] {
            payload["releases"]=pair
            let combined=try parse()
            precondition(combined?.matchedReleases==2)
            precondition(combined?.title=="Sample" && combined?.release==(deluxe["id"] as? String))
        }
        for conflict in [edition("Other album",ids),edition("Sample (Live)",ids),
                         edition("Sample",Array(ids.reversed())),edition("Sample (Deluxe Edition)",[ids[0]]),
                         edition("Sample (Deluxe Edition)",[ids[0],UUID().uuidString]),
                         edition("Sample (Deluxe Edition)",ids,artist:"Other artist")] {
            payload["releases"]=[standard,conflict]
            let result=try parse()
            precondition(result==nil)
        }
        payload["releases"]=[original,deluxe]
        let unverified=try parse()
        precondition(unverified==nil)
        func options(_ rows:[Row]) throws -> Editions? {
            payload["releases"]=rows
            return Album.editions(try JSONSerialization.data(withJSONObject:payload),key:k)
        }
        let group=["id":UUID().uuidString,"title":"Sample"]
        var main=edition("Sample",ids,front:true)
        main["release-group"]=group
        var alias=edition("Another name",ids,front:true)
        alias["release-group"]=group
        alias["barcode"]="000123"
        let chosen=alias["id"] as! String
        let result=try options([alias,main,alias])!
        let reversed=try options([main,alias])!
        precondition(result.options.count==2 && result.automatic?.title=="Sample")
        precondition(result.automatic?.release==reversed.automatic?.release)
        precondition(result.selected(chosen)?.details=="000123" && result.selected("absent")==nil)
        precondition(result.valid(for:k))
        for var conflict in [edition("Alternate",Array(ids.reversed())),edition("Alternate",[ids[0]]),
                             edition("Alternate",ids,artist:"Someone else")] {
            conflict["release-group"]=group
            let manual=try options([alias,conflict])!
            precondition(manual.automatic==nil && manual.options.count==2)
            precondition(manual.selected(chosen)?.title=="Another name")
        }
        var wrongOrder=medium,invalid=alias
        wrongOrder["tracks"]=Array(songs.reversed())
        invalid["media"]=[wrongOrder]
        let rejected=try options([invalid])
        precondition(rejected==nil)
        print("album, guest credit, mismatched sectors, edition aliases, cover and conflict checks OK")
        return result
    }
    static func testLyrics(_ root:URL) throws {
        let k=LyricKey(disc:"demo",track:4,title:"One",artist:"T feat. B",album:"Two",seconds:180)
        let input="[offset:100]\r\n[00:00.50][00:06.50]Sample\r\n[00:06.50]示例\r\n[00:03.234]Line 2\n[99:02.5]Out"
        let sheet=Sheet.parse(input,source:"test",duration:k.seconds)!
        precondition(sheet.lines.count==3 && sheet.lines[2].translation=="示例")
        precondition(sheet.position(at:0.39)==nil && sheet.position(at:0.40)==0)
        precondition(sheet.position(at:6.5)==2 && sheet.position(at:3.134)==1)
        precondition(sheet.position(at:0.7)==0 && sheet.position(at:.infinity)==nil)
        let a: [String:Any]=["id":1,"trackName":"One (feat. B)","artistName":"T","albumName":"Two","duration":180,"syncedLyrics":"[00:02.00]A\n[02:33.50]B"]
        var bad=a;bad["duration"]=197
        var wrong=a;wrong["trackName"]="One - live"
        var partial=a;partial["id"]=2;partial["trackName"]="One";partial["syncedLyrics"]="[00:10.0]A"
        let data=try JSONSerialization.data(withJSONObject:[bad,wrong,partial,a])
        let match=LyricsAPI.choose(data,key:k)
        precondition(match?.source=="LRCLIB · #1")
        let rejected=try JSONSerialization.data(withJSONObject:[bad,wrong])
        precondition(LyricsAPI.choose(rejected,key:k)==nil)
        let store=Lyrics(base:root)
        store.load(k,offline:true);precondition(store.sheet==nil && !store.loading)
        store.attach(Data(input.utf8),translation:false,for:k)
        store.attach(Data("[00:03.20]第二行".utf8),translation:true,for:k)
        store.load(k,offline:true)
        precondition(store.sheet?.lines[1].translation=="第二行")
        let cache=LocalTranslation.Cache(root)
        let demo=[LocalTranslation.hash("Sample"):"样本",LocalTranslation.hash("Line 2"):"不得覆盖人工译文"]
        try cache.write(demo,to:cache.url(k))
        store.load(k,offline:true)
        precondition(store.sheet?.lines[0].translation=="样本")
        precondition(store.sheet?.lines[1].translation=="第二行")
        precondition(store.sheet?.lines[2].translation=="示例")
        precondition(store.sheet?.lines.map(\.time)==sheet.lines.map(\.time))
        precondition(store.sheet?.lines.map(\.text)==sheet.lines.map(\.text))
        precondition(LocalTranslation.unique(sheet.lines).count==2)
        precondition(!LocalTranslation.needs(Line(id:1,time:0,text:"原来的中文")))
        store.load(nil,offline:true);precondition(store.sheet==nil)
        print("Translation merge, original timing, offline read, manual priority OK")
        print("LRC offset, bilingual timestamps, metadata, ranking, offline cache, reverse seek OK")
    }
    @MainActor static func testRetries() async throws {
        typealias Failure=Catalog.HTTPFailure
        precondition(Catalog.retryDelay(Failure(status:404,retryAfter:nil),attempt:0)==nil)
        precondition(Catalog.retryDelay(Failure(status:429,retryAfter:"12"),attempt:0)==12)
        precondition(Catalog.retryDelay(Failure(status:503,retryAfter:"180"),attempt:1)==nil)
        precondition(Catalog.retryDelay(URLError(.serverCertificateUntrusted),attempt:0)==nil)
        var attempts=0,delays=[Double]()
        let data=try await Catalog.withRetries(wait:{delays.append($0)}) {
            attempts+=1
            if attempts==1{throw URLError(.timedOut)}
            if attempts==2{throw Failure(status:503,retryAfter:nil)}
            return Data([42])
        }
        precondition(attempts==3 && delays==[2,5] && data==Data([42]))
        attempts=0
        do {
            _=try await Catalog.withRetries(wait:{_ in}) {
                attempts+=1
                throw URLError(.networkConnectionLost)
            }
            preconditionFailure("retry limit")
        }catch{precondition(attempts==3)}
        let cancelled=Task {
            try await Catalog.withRetries(wait:{_ in
                withUnsafeCurrentTask{$0?.cancel()}
            }) {
                attempts+=1
                throw URLError(.timedOut)
            }
        }
        do {
            _=try await cancelled.value
            preconditionFailure("cancellation ignored")
        }catch is CancellationError{precondition(attempts==4)}
        print("transient retries, Retry-After, terminal errors, attempt limit and cancellation OK")
    }
    static func main() throws {
        var finished=false
        Task { @MainActor in
            do {try await testRetries();finished=true}
            catch {fatalError("retry tests failed: "+String(describing:error))}
        }
        wait{finished}
        let root=FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString,isDirectory:true)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:false)
        defer {try? FileManager.default.removeItem(at:root)}
        try testLyrics(root)
        let cd=Disc(root:root,dev:"/dev/mock",fsid:1)
        for name in ["10 后.aiff","2 前.AIFF"] { try silence(root.appendingPathComponent(name)) }
        try FileManager.default.createSymbolicLink(at:root.appendingPathComponent("4 假.aiff"),withDestinationURL:root.appendingPathComponent("10 后.aiff"))
        let toc:[String:Any]=["Sessions":[["Leadout Block":300,"Track Array":[["Data":false,"Point":1,"Start Block":150],["Data":false,"Point":2,"Start Block":225]]]]]
        let data=try PropertyListSerialization.data(fromPropertyList:toc,format:.xml,options:0)
        try data.write(to:root.appendingPathComponent(".TOC.plist"))
        precondition(DiscKey(data,count:1)==nil)
        let k=DiscKey(data,count:2)!
        precondition(Album.parse(Data("{}".utf8),key:k)==nil)
        let choices=try testAlbum(k)
        print("hardware",Hardware.read(),"output options",Output.list().count)
        let tracks=try cd.songs()
        precondition(tracks.map{$0.title} == ["前","后"])
        precondition(clockText(125)=="2:05")
        print("physical audio volumes",Disc.list().count,"sorting, filtering OK")
        var disks=[cd]
        var competing:String?
        let deck=Deck(volumes:{disks},reader:{_ in competing})
        deck.mode = .own
        deck.offline=true
        deck.begin()
        deck.automatic()
        wait{deck.playing || !deck.message.isEmpty}
        print(deck.message)
        precondition(deck.playing)
        wait{deck.hasNextScheduled}
        let suite="TingDisc.test."+UUID().uuidString
        defer{UserDefaults.standard.removePersistentDomain(forName:suite)}
        deck.editionPreferences=UserDefaults(suiteName:suite)!
        deck.editions=choices
        let pinned=choices.options.first{$0.barcode=="000123"}!.release
        deck.chooseRelease(pinned,discID:"old disc")
        precondition(deck.pinnedRelease==nil)
        deck.chooseRelease(pinned,discID:k.id)
        precondition(deck.playing && deck.hasNextScheduled && deck.album?.title=="Another name")
        deck.editionPreferences=UserDefaults(suiteName:suite)!
        deck.pinnedRelease=nil
        deck.lookupAlbum()
        precondition(deck.pinnedRelease==pinned && deck.album?.release==pinned)
        deck.chooseRelease(nil,discID:k.id)
        precondition(deck.pinnedRelease==nil && deck.album?.title=="Sample" && deck.playing)
        print("offline edition switch, playback continuity, remembered choice, reset and stale disc guard OK")
        deck.toggle();precondition(!deck.playing)
        deck.toggle();precondition(deck.playing)
        wait{deck.current == 1 && deck.playing}
        wait{deck.progress>0 && deck.progress<0.95}
        wait{deck.message == "已播放完毕"}
        precondition(!deck.playing)
        deck.start(0,at:0.3)
        wait{deck.playing}
        disks=[]
        deck.refresh()
        precondition(!deck.playing && deck.songs.isEmpty && deck.disc==nil && deck.editions==nil)
        disks=[cd]
        deck.refresh()
        wait{deck.pendingResume}
        deck.resume()
        wait{deck.playing}
        precondition(deck.current==0 && deck.progress>=0.29)
        deck.setOrder(.all)
        deck.start(1,at:0.4)
        wait{deck.playing && deck.current==0}
        deck.setOrder(.random)
        deck.advance()
        wait{deck.current==1 && deck.playing}
        deck.toggle()
        deck.seek(0.25)
        wait{!deck.working}
        precondition(!deck.playing && deck.progress==0.25)
        competing="测试播放器"
        deck.verifyOwnership()
        wait{deck.pendingResume}
        precondition(!deck.playing && !deck.hasNextScheduled && deck.message.contains("已释放"))
        competing=nil
        deck.resume()
        wait{deck.playing}
        deck.stop()
        print("competing reader, release and resume OK")
        print("verified scheduled transition, same-disc resume, loop, shuffle, paused seek")
        print("silent AIFF playback, pause/resume, next, end, seek, drive loss OK")
    }
}
