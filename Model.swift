import AppKit
import AVFoundation
import SwiftUI
import Darwin

let home = FileManager.default.homeDirectoryForCurrentUser
let support = home.appendingPathComponent("Library/Application Support/CD-Autoplay")
let config = support.appendingPathComponent("config.json")
let helper = home.appendingPathComponent(".local/bin/auto_play_cd.py")
let ourName = "听碟"
let externalApp = URL(fileURLWithPath: "/Applications/NeteaseMusic.app")

struct Song: Identifiable, Equatable {
    let url: URL
    let seconds: Double
    var id: URL { url }
    var title: String {
        let s = url.deletingPathExtension().lastPathComponent
        let stripped = s.replacingOccurrences(of: #"^\s*\d+[\s._、-]+"#, with: "", options: .regularExpression)
        return stripped.isEmpty ? s : stripped
    }
}
func clockText(_ seconds: Double) -> String {
    guard seconds.isFinite && seconds > 0 else {return "0:00"}
    return String(format:"%d:%02d",Int(seconds)/60,Int(seconds)%60)
}
func ordered(_ files:[URL]) -> [URL] {
    files.filter{["aif","aiff","aifc"].contains($0.pathExtension.lowercased())}
        .sorted{$0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending}
}
func cString<T>(_ x: inout T) -> String {
    withUnsafeBytes(of: &x){String(decoding:$0.prefix(while:{$0 != 0}),as:UTF8.self)}
}
struct Disc: Equatable {
    let root:URL
    let dev:String
    let fsid:Int32
    static func list() -> [Disc] {
        var info: UnsafeMutablePointer<statfs>?
        let count = getmntinfo(&info, MNT_NOWAIT)
        guard count>0,let info else{return []}
        return (0..<Int(count)).compactMap { i in
            var fs=info[i]
            guard cString(&fs.f_fstypename) == "cddafs" else{return nil}
            let path=cString(&fs.f_mntonname)
            guard path.hasPrefix("/Volumes/") else{return nil}
            return Disc(root: URL(fileURLWithPath:path,isDirectory:true),dev:cString(&fs.f_mntfromname),fsid:fs.f_fsid.val.0)
        }
    }
    func songs() throws -> [Song] {
        let urls=try FileManager.default.contentsOfDirectory(at:root,includingPropertiesForKeys:[.fileSizeKey,.isSymbolicLinkKey,.isRegularFileKey],options:[.skipsHiddenFiles])
        return try ordered(urls).compactMap { url in
            let v=try url.resourceValues(forKeys:[.fileSizeKey,.isSymbolicLinkKey,.isRegularFileKey])
            guard v.isSymbolicLink != true && v.isRegularFile == true else{return nil}
            // The macOS CD-DA filesystem exposes a 2352-byte header, then stereo 16-bit PCM.
            return Song(url:url,seconds:Double(max(0,(v.fileSize ?? 0)-2352))/176400)
        }
    }
}
func execute(_ path:String,_ args:[String]) -> (Int32,String) {
    let p=Process(),pipe=Pipe()
    p.executableURL=URL(fileURLWithPath:path)
    p.arguments=args
    p.standardOutput=pipe
    p.standardError=pipe
    do {
        try p.run()
        let data=pipe.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        return (p.terminationStatus,String(decoding:data,as:UTF8.self).trimmingCharacters(in:.whitespacesAndNewlines))
    } catch {return (-1,error.localizedDescription)}
}
func checkOtherReader(_ cd:Disc) -> String? {
    let r=execute("/usr/sbin/lsof",["-nP","+c","0","-Fpcn","-a","-c","NeteaseMusic","-c","Music","-c","afplay","-c","IINA","-c","mpv","-c","VLC"])
    var app=""
    for line in r.1.split(separator:"\n") {
        if line.hasPrefix("c"){ app=String(line.dropFirst()) }
        if line.hasPrefix("n"+cd.root.path+"/") || line=="n"+cd.dev || line=="n"+cd.dev.replacingOccurrences(of:"/dev/",with:"/dev/r") {
            return app.hasPrefix("Netease") ? "网易云音乐" : app
        }
    }
    return nil
}

enum ListenMode:String,CaseIterable {
    case own="tingdisc", netease="netease", manual="manual"
    var label:String{ switch self {case .own:return "用听碟播放";case .netease:return "用网易云音乐播放";case .manual:return "不自动播放"} }
}

final class Deck:ObservableObject {
    let lyrics=Lyrics()
    var subtitleWindow:NSPanel?
    @Published var dragging:Double?
    @Published var showEject=false
    @Published var disc:Disc?
    @Published var songs:[Song]=[]
    @Published var current=0
    @Published var playing=false
    @Published var working=false
    @Published var progress=0.0
    @Published var volume:Double=0.7 {didSet{node.volume=Float(volume)}}
    @Published var message=""
    @Published var mode:ListenMode = .netease
    enum Order:String,CaseIterable { case sequence="顺序播放", one="单曲循环", all="整盘循环", random="随机播放" }
    @Published var order=Order.sequence
    @Published var mini=false
    @Published var info=false
    @Published var offline=UserDefaults.standard.bool(forKey:"offline")
    @Published var album:Album?
    @Published var editions:Editions?
    @Published var pinnedRelease:String?
    @Published var showEditions=false
    var editionPreferences=UserDefaults.standard
    @Published var cover:NSImage?
    @Published var tintColor=NSColor.systemIndigo
    @Published var lookup=""
    @Published var hardware=Hardware()
    @Published var outputs=[Output(id:0,name:"跟随系统")]
    @Published var output:UInt32=0
    @Published var pendingResume=false
    var key:DiscKey?
    private var request:Task<Void,Never>?
    private var lookupID=0
    private var lastRequest=Date.distantPast
    private var bookmark:(id:String,index:Int,seconds:Double,when:Date)?
    private let remote=Remote()
    private var history=[Int]()
    private var upcoming=[Int]()
    private var queued:(index:Int,file:AVAudioFile)?
    var hasNextScheduled:Bool{queued != nil}
    private var preloading=false
    private var attempted=false
    private var engineObserver:NSObjectProtocol?
    private var stalled=0
    private var ejecting=false
    private var deviceChanged=false
    private var autoConsumed=false
    private var sequenceNumber=0
    var albumName:String{album?.title ?? disc?.root.lastPathComponent ?? "音乐 CD"}
    func title(_ i:Int)->String{
        if let a=album,a.tracks.indices.contains(i){return a.tracks[i].title}
        guard songs.indices.contains(i) else{return "等待音乐 CD"}
        let name=songs[i].title
        return ["audio track","音轨","track","音頻軌","音频轨道"].contains(name.lowercased()) ? String(format:"音轨 %02d",i+1):name
    }
    func artist(_ i:Int)->String{
        guard let a=album,a.tracks.indices.contains(i) else{return albumName}
        return a.tracks[i].artist
    }
    var driveState:String{
        if ejecting{return "正在退盘"}
        if looking{return "正在读取曲目"}
        if disc != nil{return playing ? "正在播放":(audio != nil ? "已暂停":(songs.isEmpty ? "等待读取":"光盘已就绪"))}
        return hardware.name.isEmpty ? "未连接光驱":"光驱已连接 · 等待光盘"
    }
    var canNext:Bool{!songs.isEmpty && (current+1<songs.count || order == .all || order == .random)}
    var canResume:Bool{
        guard let b=bookmark,b.id==key?.id,songs.indices.contains(b.index),Date().timeIntervalSince(b.when)<600 else{return false}
        return true
    }
    func refreshHardware(){
        DispatchQueue.global(qos:.utility).async{
            let h=Hardware.read(),o=Output.list()
            DispatchQueue.main.async {
                self.hardware=h
                if self.outputs != o {self.outputs=o}
                if self.output != 0 && !o.contains(where:{$0.id==self.output}){self.changeOutput(0)}
            }
        }
    }
    @Published var looking=false
    @Published var alertText=""
    private let engine=AVAudioEngine()
    private let node=AVAudioPlayerNode()
    private var audio:AVAudioFile?
    private var timer: Timer?
    private var ticks=0, generation=0, scanID=0
    private var offset=0.0
    private var autoplayUntil=Date.distantPast
    var chosen:Song? { songs.indices.contains(current) ? songs[current] : nil }
    var duration:Double{chosen?.seconds ?? 0}
    var installed:Bool{FileManager.default.fileExists(atPath:config.path) && FileManager.default.isExecutableFile(atPath:helper.path)}
    private let volumes:()->[Disc]
    private let otherReader:(Disc)->String?
    private var checkingReader=false
    private var priorReader:String?
    init(volumes:@escaping ()->[Disc] = Disc.list,reader:@escaping (Disc)->String? = checkOtherReader){
        self.otherReader=reader
        self.volumes=volumes
        engine.attach(node)
        engine.connect(node,to:engine.mainMixerNode,format:AVAudioFormat(standardFormatWithSampleRate:44100,channels:2))
        node.volume=Float(volume)
        if let d=try? Data(contentsOf:config),
           let c=try? JSONSerialization.jsonObject(with:d) as? [String:Any],
           let player=c["player"] as? String, let m=ListenMode(rawValue:player) {mode=m}
    }
    // One-time launch arguments for a deliberate in-place upgrade during playback.
    private var handoffAttempted=false
    func acceptHandoff()->Bool{
        guard !handoffAttempted else{return false}
        handoffAttempted=true
        let args=CommandLine.arguments
        guard let i=args.firstIndex(of:"--resume-cd"),args.count>=i+5,
              args[i+1]==key?.id,let n=Int(args[i+2]),songs.indices.contains(n-1),
              let time=Double(args[i+3]),time.isFinite,time>=0,time<songs[n-1].seconds,
              let level=Double(args[i+4]),(0...1).contains(level) else{return false}
        volume=level
        start(n-1,at:time,paused:args.contains("--paused"))
        return true
    }
    func setMode(_ value:ListenMode){
        do{
            guard installed else {alertText="未找到自动播放服务。";return}
            var dict=try JSONSerialization.jsonObject(with:Data(contentsOf:config)) as? [String:Any] ?? [:]
            dict["player"]=value.rawValue
            try JSONSerialization.data(withJSONObject:dict).write(to:config,options:.atomic)
            mode=value
            if value != .own{autoplayUntil = .distantPast}
            message="已保存，将在下次插盘时生效。"
        } catch {alertText="无法保存插盘设置。"+error.localizedDescription}
    }
    func begin(){
        guard timer==nil else{return}
        lyrics.playingTime={ [weak self] in self?.progress ?? 0 }
        refreshHardware()
        refresh()
        engineObserver=NotificationCenter.default.addObserver(forName:.AVAudioEngineConfigurationChange,object:engine,queue:.main){[weak self] _ in
            guard let self else{return}
            self.refreshHardware()
            if self.audio != nil && !self.engine.isRunning && !self.working {
                self.start(self.current,at:self.progress,paused:!self.playing)
            }
        }
        timer=Timer.scheduledTimer(withTimeInterval:0.1,repeats:true){ [weak self] _ in
            guard let self else{return}
            ticks+=1
            if ticks%20==0 {refresh();verifyOwnership()}
            if ticks%40==0 {refreshHardware()}
            if ticks%100==0 && playing {remote.update(self)}
            let old=progress
            if playing,let r=node.lastRenderTime,let p=node.playerTime(forNodeTime:r),p.sampleRate>0 {
                progress=min(duration,max(0,offset+Double(p.sampleTime)/p.sampleRate))
            }
            if playing {
                if duration-progress<8 {prepareNext()}
                stalled=old==progress ? stalled+1:0
                if stalled>=100 && !working {
                    preserve()
                    stop()
                    message="读盘进度已停滞，请检查光驱后继续。"
                    pendingResume=canResume
                }
            }
        }
    }
    func refresh(_ force:Bool=false) {
        let discs=volumes()
        let next=discs.count==1 ? discs.first:nil
        if disc != next {
            let lost=disc != nil && !ejecting && audio != nil
            if lost {preserve()}
            if disc != nil {autoplayUntil = .distantPast}
            stop()
            request?.cancel();lookupID+=1;key=nil;album=nil;cover=nil;lookup=""
            editions=nil;pinnedRelease=nil;showEditions=false;remote.image=nil
            tintColor = .systemIndigo;history=[];upcoming=[];autoConsumed=false
            pendingResume=false;refreshHardware()
            disc=next; current=0; songs=[]; message=""
            scanID+=1;looking=false
            if lost && next==nil{message="光盘连接中断。重新连接同一张盘可继续播放。";return}
        } else if !force {
            if next==nil && discs.count>1{message="检测到多张 CD，请只保留一张。"}
            if autoplayUntil>Date(),!working,!playing,!looking {
                if !songs.isEmpty {playInserted()}
                else if next != nil {refresh(true)}
            }
            return
        }
        guard let next else {
            message=discs.count>1 ? "检测到多张 CD，请只保留一张。" : (force ? "暂未检测到音乐 CD。请检查光驱连接。":"")
            return
        }
        if force && (playing || audio != nil) {lookupAlbum(retry:true);return}
        guard !looking, !playing, !working else{return}
        looking=true
        let seq=scanID
        DispatchQueue.global(qos:.userInitiated).async {
            let result=Result { try next.songs() }
            let discKey=(try? result.get()).flatMap{DiscKey.read(next.root,count:$0.count)}
            DispatchQueue.main.async {
                guard seq==self.scanID else{return}
                self.looking=false
                switch result {
                case .success(let list):
                    self.songs=list
                    if self.key?.id != discKey?.id {
                        self.editions=nil;self.pinnedRelease=nil;self.showEditions=false
                        self.album=nil;self.cover=nil;self.remote.image=nil;self.tintColor = .systemIndigo
                    }
                    self.key=discKey
                    self.pendingResume=self.canResume
                    self.lookupAlbum(retry:force)
                    self.message=list.isEmpty ? "未找到 AIFF 音轨，请稍后刷新。":""
                    if self.current>=list.count {self.current=0}
                    if !list.isEmpty && self.acceptHandoff(){return}
                    if self.autoplayUntil>Date(),!list.isEmpty {
                        self.playInserted()
                    }
                case .failure(let e):self.message="读取失败，请检查可移动卷访问权限。"+e.localizedDescription
                }
            }
        }
    }
    func automatic(){
        guard mode == .own,!ejecting else{return}
        refresh()
        guard !playing,!working,!autoConsumed else{return}
        autoplayUntil=Date().addingTimeInterval(12)
        refresh()
    }
    func setOffline(_ flag:Bool){
        offline=flag;UserDefaults.standard.set(flag,forKey:"offline")
        lookupAlbum()
    }
    func setCover(_ data:Data){
        guard let image=NSImage(data:data) else{return}
        cover=image;tintColor=image.albumColor
        remote.image=nil;remote.update(self)
    }
    // Selecting a release changes only metadata. Keep the audio engine and playhead running.
    func chooseRelease(_ release:String?,discID:String) {
        guard let k=key,k.id==discID,let choices=editions,
              release==nil || choices.selected(release) != nil else{return}
        editionPreferences.set(release,forKey:"release."+discID)
        showEditions=false
        lookupAlbum()
    }
    private func presentAlbum(_ value:Album?,for k:DiscKey) {
        if album?.release != value?.release {
            cover=nil;tintColor = .systemIndigo;remote.image=nil
        }
        album=value
        if let value,cover==nil,let art=Catalog.cachedArt(k,value){setCover(art)}
        remote.update(self)
    }
    var editionStatus:String {
        if pinnedRelease != nil {
            return album==nil ? "上次选择不可用 · 请重新选择" : "已记住版本"
        }
        if let album{return album.matchSummary}
        return editions==nil ? "暂无唱片信息" : "版本有差异 · 请选择"
    }
    func lookupAlbum(retry:Bool=false) {
        request?.cancel();lookupID+=1
        guard let k=key else{lookup=songs.isEmpty ? "":"无可匹配的曲目表";return}
        let token=lookupID
        pinnedRelease=editionPreferences.string(forKey:"release."+k.id)
        if editions==nil {editions=Catalog.cachedEditions(k)}
        if let choices=editions {
            presentAlbum(choices.selected(pinnedRelease),for:k)
        } else if let saved=Catalog.cached(k),pinnedRelease==nil || pinnedRelease==saved.release {
            presentAlbum(saved,for:k)
        }
        if offline {lookup="离线 · "+editionStatus;return}
        let query=editions==nil || retry
        if !query && (album==nil || cover != nil){lookup=editionStatus;return}
        let delay=query ? max(0,1.2-Date().timeIntervalSince(lastRequest)) : 0
        if query {lastRequest=Date().addingTimeInterval(delay)}
        lookup=query ? "正在匹配唱片…" : editionStatus
        request=Task { @MainActor [weak self] in
            guard let self else{return}
            do{
                if query {
                    try await Task.sleep(nanoseconds:UInt64(delay*1e9))
                    let result=try await Catalog.editions(k){ [weak self] attempt in
                        guard let self,token==self.lookupID,!Task.isCancelled else{return}
                        self.lookup="唱片资料 · 正在重试 \(attempt)/2"
                    }
                    guard token==self.lookupID,!Task.isCancelled else{return}
                    guard let result,result.valid(for:k) else{
                        self.lookup=self.album==nil ? "没有可选的精确匹配" : "未找到新版本 · 保留缓存"
                        return
                    }
                    var choices=result
                    // A refresh must not silently discard a previously chosen release.
                    if let pin=self.pinnedRelease,result.selected(pin)==nil,
                       let previous=self.editions?.selected(pin) {
                        choices=Editions(options:result.options+[previous],automatic:result.automatic)
                    }
                    self.editions=choices
                    Catalog.save(try JSONEncoder().encode(choices),to:Catalog.path(k,"editions"))
                    self.presentAlbum(choices.selected(self.pinnedRelease),for:k)
                }
                self.lookup=self.editionStatus
                guard let a=self.album,self.cover==nil || retry else{return}
                let data=try await Catalog.artwork(k,album:a){ [weak self] attempt in
                    guard let self,token==self.lookupID,!Task.isCancelled else{return}
                    self.lookup="已匹配 · 封面重试 \(attempt)/2"
                }
                guard token==self.lookupID,!Task.isCancelled else{return}
                self.setCover(data);self.lookup=self.editionStatus
            }catch{
                guard token==self.lookupID,!Task.isCancelled else{return}
                if self.album != nil {
                    self.lookup=self.cover==nil ? "已匹配 · 暂无封面":"使用本机缓存"
                } else if self.editions != nil {
                    self.lookup=self.editionStatus
                } else if (error as? Catalog.HTTPFailure)?.status==404 {
                    self.lookup="资料库暂无这张唱片"
                } else {
                    self.lookup="暂时无法获取唱片资料 · 可点刷新"
                }
            }
        }
    }
    // Require two consecutive samples. A short scan by another app should not interrupt a song.
    func verifyOwnership(){
        guard !checkingReader,!working,audio != nil,let cd=disc else{return}
        checkingReader=true
        let seq=generation
        DispatchQueue.global(qos:.utility).async {
            let owner=self.otherReader(cd)
            DispatchQueue.main.async {
                self.checkingReader=false
                guard self.generation==seq,self.audio != nil,self.disc==cd else{return}
                guard let owner else{self.priorReader=nil;return}
                if self.priorReader != owner {self.priorReader=owner;return}
                self.preserve()
                self.stop()
                self.pendingResume=self.canResume
                self.message=owner+" 也打开了这张 CD。听碟已释放光盘，关闭占用后可继续。"
            }
        }
    }
    func preserve(){
        if let id=key?.id,chosen != nil{bookmark=(id,current,progress,Date())}
    }
    func playInserted(){
        autoplayUntil = .distantPast
        guard !autoConsumed,mode == .own else{return}
        if canResume {resume()}else{start(0)}
    }
    func resume(){
        guard canResume,let b=bookmark else{pendingResume=false;return}
        start(b.index,at:b.seconds)
    }
    private func resetAudio(){
        generation+=1;sequenceNumber+=1;priorReader=nil;playing=false;working=false;stalled=0
        queued=nil;attempted=false;preloading=false
        node.stop();engine.stop();audio=nil;progress=0;offset=0;dragging=nil
    }
    func stop(){
        resetAudio();remote.clear()
    }
    func toggle(){
        guard !working else{return}
        if playing{node.pause();playing=false;remote.update(self)}
        else if audio != nil,engine.isRunning {node.play();playing=true;remote.update(self)}
        else if pendingResume && canResume {resume()}
        else {start(current,at:progress)}
    }
    func seek(_ seconds:Double){
        guard seconds.isFinite else{return}
        start(current,at:max(0,min(seconds,duration)),paused:audio != nil && !playing)
    }
    func setOrder(_ new:Order) {
        guard order != new else{return}
        order=new;history=[];upcoming=[]
        if queued != nil {seek(progress)}
        else {sequenceNumber+=1;preloading=false;attempted=false}
    }
    private func following(manual:Bool=false)->Int?{
        guard !songs.isEmpty else{return nil}
        if order == .one && !manual{return current}
        if order == .random {
            if upcoming.isEmpty {upcoming=songs.indices.filter{$0 != current}.shuffled()}
            return upcoming.last ?? current
        }
        if current+1<songs.count{return current+1}
        return order == .all ? 0:nil
    }
    func advance(){
        guard !working,let i=following(manual:true) else{return}
        start(i)
    }
    func previous(){
        guard !working else{return}
        if order == .random,let i=history.popLast(){start(i,rewinding:true)}
        else{start(max(0,current-1))}
    }
    func select(_ index:Int,rewinding:Bool=false){
        if current != index && order == .random {
            if !rewinding{history.append(current)}
            if history.count>100{history.removeFirst()}
            upcoming.removeAll{$0==index}
        }
        current=index
    }
    func changeOutput(_ id:UInt32){
        guard id != output,!ejecting else{return}
        let paused = !playing,pos=progress,restart=audio != nil || working
        resetAudio()
        if Output.apply(id,to:engine) {output=id}
        else {output=0;_ = Output.apply(0,to:engine);alertText="此输出暂时不可用，已尝试切回系统输出。"}
        deviceChanged=true
        if restart {start(current,at:pos,paused:paused)}
    }
    private func schedule(_ f:AVAudioFile,_ index:Int,from pos:AVAudioFramePosition){
        let id=generation
        node.scheduleSegment(f,startingFrame:pos,frameCount:AVAudioFrameCount(f.length-pos),at:nil,completionCallbackType:.dataPlayedBack){[weak self] _ in
            DispatchQueue.main.async{ [weak self] in
                guard let self,self.generation==id,self.current==index else{return}
                if let q=self.queued,let previous=self.audio {
                    self.offset-=Double(previous.length)/previous.processingFormat.sampleRate
                    self.audio=q.file;self.select(q.index);self.queued=nil
                    self.progress=0;self.stalled=0;self.attempted=false;self.preloading=false
                    self.sequenceNumber+=1;self.remote.update(self)
                    if self.duration<=8 {self.prepareNext()}
                }else if let next=self.following(){self.start(next)}
                else {self.stop();self.current=0;self.message="已播放完毕"}
            }
        }
    }
    private func prepareNext(){
        // Queue at most one more CD file. Stale reads are discarded on stop, seek or media change.
        guard playing,!attempted,!preloading,queued==nil,let i=following(),let cd=disc else{return}
        attempted=true;preloading=true
        let seq=sequenceNumber,song=songs[i]
        DispatchQueue.global(qos:.userInitiated).async {
            let f=try? AVAudioFile(forReading:song.url)
            DispatchQueue.main.async{
                guard self.sequenceNumber==seq else{return}
                self.preloading=false
                guard let f,f.length>0,f.processingFormat.sampleRate==44100,f.processingFormat.channelCount==2,
                      self.volumes().contains(cd),self.audio != nil,self.engine.isRunning else{return}
                self.queued=(i,f)
                self.schedule(f,i,from:0)
            }
        }
    }
    func start(_ index:Int,at seconds:Double=0,paused:Bool=false,rewinding:Bool=false){
        guard songs.indices.contains(index),let cd=disc,!ejecting else{return}
        let song=songs[index]
        resetAudio();select(index,rewinding:rewinding);working=true;message=""
        autoConsumed=true;autoplayUntil = .distantPast
        let seq=generation
        DispatchQueue.global(qos:.userInitiated).async {
            if let owner=self.otherReader(cd){
                DispatchQueue.main.async{
                    guard seq==self.generation else{return}
                    self.stop();self.message="请先退出正在读盘的 "+owner+"，再点播放。"
                }
                return
            }
            let file=Result {try AVAudioFile(forReading:song.url)}
            DispatchQueue.main.async{
                guard seq==self.generation else{return}
                self.working=false
                guard self.volumes().contains(cd) else {self.refresh();return}
                do {
                    let f=try file.get()
                    let rate=f.processingFormat.sampleRate
                    guard f.length>0,rate==44100,f.processingFormat.channelCount==2 else{
                        self.stop();self.message="无法读取这条音轨。";return
                    }
                    self.audio=f
                    let pos=max(0,min(f.length-1,AVAudioFramePosition(seconds*rate)))
                    self.offset=Double(pos)/rate;self.progress=self.offset
                    if self.deviceChanged && self.output==0 {_ = Output.apply(0,to:self.engine)}
                    try self.engine.start()
                    self.schedule(f,index,from:pos)
                    if !paused{self.node.play();self.playing=true}
                    self.bookmark=nil;self.pendingResume=false
                    self.remote.bind(self);self.remote.update(self)
                    if self.duration-self.offset<=8{self.prepareNext()}
                }catch{self.stop();self.message="播放失败。"+error.localizedDescription}
            }
        }
    }
    func sendExternal(){
        guard let cd=disc,!songs.isEmpty,!working else{return}
        stop();let paths=songs.map{$0.url.path}
        working=true
        let seq=generation
        DispatchQueue.global(qos:.userInitiated).async{
            let owner=self.otherReader(cd)
            let result = owner==nil && Disc.list().contains(cd) ? execute("/usr/bin/open",["-a",externalApp.path]+paths) : (-1,"")
            DispatchQueue.main.async{
                guard self.generation==seq else{return}
                self.working=false
                if let owner {self.message=owner+" 已在读取这张 CD。"}
                else {self.message=result.0==0 ? "已将音轨按顺序交给网易云音乐。":"打开网易云失败，请检查软件或光盘。"}
            }
        }
    }
    func eject(){
        guard let cd=disc else{return}
        stop();ejecting=true;bookmark=nil;pendingResume=false;working=true;message="正在释放光驱…"
        let seq=generation
        DispatchQueue.global(qos:.userInitiated).async{
            let result:(Int32,String)
            if !Disc.list().contains(cd) {result=(-1,"光盘已变更，请重新检测。")}
            else if FileManager.default.isExecutableFile(atPath:helper.path){result=execute(helper.path,["eject"])}
            else {
                do{try NSWorkspace.shared.unmountAndEjectDevice(at:cd.root);result=(0,"")}
                catch{result=(-1,error.localizedDescription)}
            }
            DispatchQueue.main.async{
                self.ejecting=false
                if result.0 != 0 {self.alertText=result.1}
                if seq==self.generation{
                    self.working=false;self.message=result.0==0 ? "已发送弹出指令。":"请关闭占用光盘的程序后重试。"
                    self.refresh()
                }
                if self.disc==cd && result.0 != 0 {self.message="未强制退出其他程序。"}
            }
        }
    }
}
