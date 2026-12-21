import SwiftUI
import AppKit

let amber=Color(red:1,green:0.72,blue:0.34)
let ink=Color(red:0.085,green:0.086,blue:0.107)
let muted=Color.white.opacity(0.6)
struct CompactDisc:View{
    var loaded:Bool
    var spinning:Bool
    var art:NSImage?
    var body:some View{
        ZStack{
            Circle().fill(AngularGradient(colors:[.white,Color(red:0.52,green:0.64,blue:0.79),.white,.mint,.white,.pink.opacity(0.7),.white,.gray,.white,.cyan.opacity(0.7),.purple.opacity(0.9),.white],center:.center))
                .overlay(Circle().stroke(.white.opacity(0.85),lineWidth:2))
                .overlay(Circle().inset(by:7).stroke(.black.opacity(0.23),lineWidth:1))
                .overlay(Canvas { ctx,size in
                    for i in stride(from:0.20,to:0.47,by:0.009){
                        let r=size.width*i
                        ctx.stroke(Path(ellipseIn:CGRect(x:size.width/2-r,y:size.height/2-r,width:2*r,height:2*r)),with:.color(.black.opacity(0.09)),lineWidth:0.55)
                    }
                })
                .saturation(loaded ? 0.96:0.58)
            if let art{
                Image(nsImage:art).resizable().scaledToFill().clipShape(Circle()).scaleEffect(0.90)
                Circle().stroke(.white.opacity(0.5),lineWidth:1).scaleEffect(0.90)
                Circle().fill(ink).scaleEffect(0.155)
                Circle().stroke(.white.opacity(0.58),lineWidth:4).scaleEffect(0.145)
            }else{
            Circle().fill(ink).scaleEffect(0.44)
            Circle().stroke(amber,lineWidth:3).scaleEffect(0.405)
            Circle().fill(amber).scaleEffect(0.26)
            Circle().fill(ink).scaleEffect(0.145)
            Circle().stroke(.white.opacity(0.4),lineWidth:2).scaleEffect(0.14)
            }
        }.aspectRatio(1,contentMode:.fit)
        .rotationEffect(.degrees(spinning ? 360:0))
        .animation(spinning ? .linear(duration:5).repeatForever(autoreverses:false):.default,value:spinning)
        .shadow(color:.black.opacity(0.45),radius:14,y:9)
    }
}
struct Action:View{
    let icon:String
    let label:String
    var active=false
    var size:CGFloat=16
    var key:KeyEquivalent?
    var action:()->Void
    @Environment(\.isEnabled) var enabled
    var body:some View{
        let button=Button(action:action){
            Image(systemName:icon).font(.system(size:size,weight:.medium))
                .foregroundStyle(active ? amber:Color.white)
                .frame(width:32,height:32).background(Color.clear,in:Circle())
                .contentShape(Circle())
        }.buttonStyle(.plain).opacity(enabled ? 1:0.32).help(label).accessibilityLabel(label)
        if let key{button.keyboardShortcut(key,modifiers:[])}else{button}
    }
}
struct AlbumArt:View {
    @ObservedObject var deck:Deck
    @ObservedObject var words:Lyrics
    var body:some View {
        Group{
            if let album=deck.cover{
                Button{withAnimation(.easeInOut(duration:0.25)){words.recordView.toggle()}}label:{
                    ZStack{
                        if words.recordView{
                            CompactDisc(loaded:true,spinning:deck.playing,art:nil)
                                .frame(width:190,height:190).offset(x:41)
                        }
                        let edge:CGFloat=words.recordView ? 174:222
                        Image(nsImage:album).resizable().scaledToFit()
                            .frame(width:edge,height:edge)
                            .clipShape(RoundedRectangle(cornerRadius:12,style:.continuous))
                            .overlay(RoundedRectangle(cornerRadius:12,style:.continuous).stroke(.white.opacity(0.18),lineWidth:1))
                            .shadow(color:.black.opacity(0.40),radius:15,y:9)
                            .offset(x:words.recordView ? -41:0)
                    }.frame(width:286,height:224).contentShape(Rectangle())
                }.buttonStyle(.plain).help(words.recordView ? "显示完整封面":"显示唱片与封面")
                    .accessibilityLabel(words.recordView ? "显示完整封面":"显示唱片与封面")
            }else{
                CompactDisc(loaded:deck.disc != nil,spinning:deck.playing,art:nil).frame(width:214,height:224)
            }
        }
    }
}
struct Player:View {
    @ObservedObject var deck:Deck
    @ObservedObject var words:Lyrics
    init(deck:Deck){self.deck=deck;self.words=deck.lyrics}
    var status:String{
        if !deck.message.isEmpty {return deck.message}
        if deck.songs.isEmpty {return "插入音乐 CD 即可直接播放"}
        return [deck.lookup,"CD 音质 · 16 bit / 44.1 kHz"].filter{!$0.isEmpty}.joined(separator:"    /    ")
    }
    var orderMenu:some View{
        Menu {
            Picker("播放方式",selection:Binding(get:{deck.order},set:deck.setOrder)){
                ForEach(Deck.Order.allCases,id:\.self){o in Text(o.rawValue).tag(o)}
            }.pickerStyle(.inline)
        } label:{
            let icons:[Deck.Order:String]=[.sequence:"arrow.right",.one:"repeat.1",.all:"repeat",.random:"shuffle"]
            Image(systemName:icons[deck.order]!).foregroundStyle(deck.order == .sequence ? Color.white:amber).font(.system(size:17)).frame(width:32,height:32)
        }.menuStyle(.borderlessButton).menuIndicator(.hidden).frame(width:32).help(deck.order.rawValue).accessibilityLabel("播放方式")
    }
    var left:some View{
        VStack(spacing:0){
            Spacer(minLength:4)
            AlbumArt(deck:deck,words:words)
            Text(deck.chosen == nil ? (deck.looking ? "正在读盘…":"等待音乐 CD"):deck.title(deck.current))
                .font(.system(size:23,weight:.semibold)).lineLimit(1).minimumScaleFactor(0.68).padding(.top,22).help(deck.title(deck.current))
            Text(deck.chosen == nil ? deck.driveState:deck.artist(deck.current))
                .font(.system(size:14,weight:.medium)).foregroundStyle(muted).lineLimit(1).minimumScaleFactor(0.8).padding(.top,5).help(deck.artist(deck.current))
            Text(deck.chosen == nil ? "CD  •  DIGITAL AUDIO":String(format:"%02d / %02d",deck.current+1,deck.songs.count)+"   ·   "+deck.albumName)
                .font(.system(size:11,weight:.medium)).foregroundStyle(amber).lineLimit(1).padding(.top,8)
            Slider(value:Binding(get:{deck.dragging ?? deck.progress},set:{deck.dragging=$0}),in:0...max(1,deck.duration),onEditingChanged:{edit in
                if !edit,let target=deck.dragging{deck.dragging=nil;deck.seek(target)}
            }).controlSize(.small).padding(.top,18).disabled(deck.chosen==nil || deck.working)
            HStack{Text(clockText(deck.dragging ?? deck.progress));Spacer();Text(clockText(deck.duration))}.monospacedDigit().font(.caption).foregroundStyle(muted)
            HStack(spacing:12){
                orderMenu.disabled(deck.working)
                Action(icon:"backward.end.fill",label:"上一首",size:19,key:.leftArrow){deck.previous()}
                    .disabled(deck.chosen==nil || deck.working)
                Button(action:deck.toggle){
                    Group{if deck.working{ProgressView().controlSize(.small)}else{Image(systemName:deck.playing ? "pause.fill":"play.fill").font(.system(size:21)).offset(x:deck.playing ? 0:1)}}
                        .frame(width:52,height:52).foregroundStyle(ink).background(amber,in:Circle())
                }.buttonStyle(.plain).keyboardShortcut(.space,modifiers:[]).help("播放或暂停（空格）").accessibilityLabel("播放或暂停").disabled(deck.chosen==nil || deck.working).opacity(deck.chosen==nil ? 0.55:1)
                Action(icon:"forward.end.fill",label:"下一首",size:19,key:.rightArrow){deck.advance()}
                    .disabled(!deck.canNext || deck.working)
                Action(icon:"stop.fill",label:"停止并释放光盘",size:13){deck.stop()}.disabled(deck.chosen==nil || deck.working)
            }.padding(.top,6)
            HStack(spacing:10){
                Image(systemName:"speaker.fill")
                Slider(value:$deck.volume,in:0...1).controlSize(.small).accessibilityLabel("音量")
                Image(systemName:"speaker.wave.3.fill")
            }.foregroundStyle(muted).font(.caption).padding(.horizontal,33).padding(.top,19)
            Spacer(minLength:10)
        }.frame(width:306).padding(.horizontal,28)
    }
    var list:some View{
        VStack(spacing:0){
            HStack{
                if let art=deck.cover{Image(nsImage:art).resizable().scaledToFill().frame(width:42,height:42).clipShape(RoundedRectangle(cornerRadius:6))}
                VStack(alignment:.leading,spacing:3){
                    Text(deck.albumName).font(.title3.bold()).lineLimit(1)
                    if let a=deck.album{Text([a.artist,a.year].filter{!$0.isEmpty}.joined(separator:" · ")).font(.caption).foregroundStyle(muted).lineLimit(1)}
                    if !deck.songs.isEmpty{Text("\(deck.songs.count) 首 · \(clockText(deck.songs.map(\.seconds).reduce(0,+)))").font(.caption2.monospacedDigit()).foregroundStyle(muted)}
                }
                Spacer()
                if !deck.songs.isEmpty{
                    Picker("内容",selection:$words.showing){
                        Text("曲目").tag(false)
                        Text("歌词").tag(true)
                    }.labelsHidden().pickerStyle(.segmented).frame(width:116)
                }
            }.padding(.horizontal,18).frame(height:67)
            Divider()
            if deck.songs.isEmpty{
                VStack(spacing:15){
                    Spacer()
                    Image(systemName:"opticaldiscdrive").font(.system(size:38,weight:.light)).foregroundStyle(amber)
                    Text(deck.looking ? "正在读取曲目":"尚无可播放的曲目").font(.system(size:16,weight:.semibold))
                    Text("连接光驱并放入音乐 CD。\n曲目会按光盘顺序显示在这里。").font(.system(size:13)).lineSpacing(5).foregroundStyle(muted).multilineTextAlignment(.center)
                    Button("重新检测"){deck.refresh(true)}.controlSize(.large).disabled(deck.looking)
                    Spacer()
                }.frame(maxWidth:.infinity)
            }else if words.showing{
                LyricPane(deck:deck,words:words)
            }else{
                ScrollViewReader{proxy in
                    ScrollView{
                        LazyVStack(spacing:3){
                            ForEach(Array(deck.songs.enumerated()),id:\.element.id){idx,s in
                                Button{deck.start(idx)}label:{
                                    HStack(spacing:10){
                                        Text(String(format:"%02d",idx+1)).font(.caption.monospacedDigit()).frame(width:21)
                                        VStack(alignment:.leading,spacing:2){
                                            Text(deck.title(idx)).lineLimit(1).font(.system(size:13,weight:.medium))
                                            if deck.album != nil{Text(deck.artist(idx)).lineLimit(1).font(.system(size:11)).foregroundStyle(muted)}
                                        }.help(deck.title(idx)+" · "+deck.artist(idx))
                                        Spacer()
                                        if idx==deck.current && deck.playing{Image(systemName:"waveform").font(.caption)}
                                        Text(clockText(s.seconds)).monospacedDigit().font(.caption)
                                    }.padding(.horizontal,10).frame(height:deck.album==nil ? 36:46).contentShape(Rectangle())
                                        .foregroundStyle(idx==deck.current ? amber:Color.white.opacity(0.86))
                                        .background(idx==deck.current ? amber.opacity(0.12):Color.clear,in:RoundedRectangle(cornerRadius:8))
                                }.buttonStyle(.plain).id(idx).disabled(deck.working)
                            }
                        }.padding(8)
                    }.onChange(of:deck.current,initial:true){_,i in proxy.scrollTo(i,anchor:.center)}
                }
            }
            if !words.showing || deck.songs.isEmpty {
            Divider()
            Button{deck.sendExternal()}label:{Label("用网易云音乐打开",systemImage:"arrow.up.forward.app").frame(maxWidth:.infinity).padding(.vertical,5)}
                .disabled(deck.songs.isEmpty || deck.working).padding(13)
            }
        }.background(.white.opacity(0.045),in:RoundedRectangle(cornerRadius:16))
        .overlay(RoundedRectangle(cornerRadius:16).stroke(.white.opacity(0.07)))
    }
    var full:some View{
        VStack(spacing:0){
            HStack{
                HStack(spacing:9){
                    Image(systemName:"opticaldisc").foregroundStyle(amber)
                    Text("听碟").font(.system(size:17,weight:.bold))
                    Text("T I N G D I S C").font(.system(size:10,weight:.semibold)).foregroundStyle(muted)
                }
                Spacer()
                Circle().fill(deck.disc == nil ? Color.gray:.mint).frame(width:7,height:7)
                Text(deck.driveState).font(.caption).foregroundStyle(muted)
                Action(icon:"pip.enter",label:"迷你播放"){deck.mini=true}
                Action(icon:"slider.horizontal.3",label:"播放设置与光驱状态"){deck.info.toggle()}.popover(isPresented:$deck.info){Details(deck:deck,words:words)}
                Action(icon:"arrow.clockwise",label:"刷新光盘"){deck.refresh(true)}.disabled(deck.working)
                Button{deck.showEject=true}label:{Label("退盘",systemImage:"eject.fill")}.controlSize(.large).disabled(deck.disc==nil || deck.working)
            }.padding(.horizontal,22).frame(height:51)
            HStack(spacing:0){left;list}.padding(.trailing,22).padding(.top,5)
            HStack{
                if deck.pendingResume{Button("继续上次播放"){deck.resume()}}
                Text(status)
                    .font(.caption).lineLimit(2).foregroundStyle(deck.message.isEmpty ? muted:amber).textSelection(.enabled)
                Spacer()
                if let choices=deck.editions,choices.options.count>1 || deck.pinnedRelease != nil {
                    Button{deck.showEditions=true}label:{
                        Label("选择版本 · \(choices.options.count)",systemImage:"square.stack").fixedSize()
                    }.popover(isPresented:$deck.showEditions,arrowEdge:.bottom){
                        EditionPicker(deck:deck,choices:choices)
                    }
                }
                Picker("插盘时",selection:Binding(get:{deck.mode},set:{deck.setMode($0)})){
                    ForEach(ListenMode.allCases,id:\.self){m in Text(m.label).tag(m)}
                }.fixedSize().disabled(!deck.installed)
            }.padding(.horizontal,24).frame(height:64)
        }.frame(minWidth:790,idealWidth:842,minHeight:618,idealHeight:645)
    }
    var body:some View{
        Group{
            if words.full{Immersive(deck:deck)}else if deck.mini{Mini(deck:deck)}else{full}
        }
        .background(RadialGradient(colors:[Color(nsColor:deck.tintColor).opacity(deck.cover==nil ? 0.14:0.49),ink],center:UnitPoint(x:0.17,y:0.21),startRadius:8,endRadius:deck.mini ? 330:550).background(ink).ignoresSafeArea())
        .animation(.easeInOut(duration:0.55),value:deck.album?.id)
        .onChange(of:deck.mini){_,small in
            DispatchQueue.main.async{
                guard let w=NSApplication.shared.windows.first(where:{$0.identifier?.rawValue=="player" || $0.title=="听碟"}) else{return}
                w.level=small ? .floating:.normal
                w.setContentSize(small ? NSSize(width:440,height:104):NSSize(width:842,height:645))
            }
        }
        .tint(amber).preferredColorScheme(.dark)
        .onAppear{deck.begin()}
        .onDisappear{if words.floating{deck.toggleSubtitle()}}
        .onChange(of:deck.lyricKey,initial:true){_,k in
            words.load(k,offline:deck.offline)
            if k==nil && deck.disc==nil {
                if words.full{deck.lyricScreen()}
                if words.floating{deck.toggleSubtitle()}
            }
        }
        .onChange(of:deck.offline){_,offline in words.load(deck.lyricKey,offline:offline)}
        .onChange(of:words.error){_,error in if !error.isEmpty{deck.alertText=error;words.error=""}}
        .onReceive(NotificationCenter.default.publisher(for:NSWindow.didExitFullScreenNotification)){_ in words.full=false}
        .onOpenURL{url in if url.scheme=="tingdisc" && url.host=="play"{deck.automatic()}}
        .alert("弹出音乐 CD？",isPresented:$deck.showEject){
            Button("取消",role:.cancel){}
            Button("停止并退盘"){deck.eject()}
        }message:{Text("会停止播放。如果网易云音乐正在使用这张光盘，也会请求它正常退出。")}
        .alert("听碟",isPresented:Binding(get:{!deck.alertText.isEmpty},set:{if !$0{deck.alertText=""}})){Button("好"){deck.alertText=""}}message:{Text(deck.alertText)}
    }
}
final class Delegate:NSObject, NSApplicationDelegate {
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool{true}
}
@main
struct TingApp:App {
    @NSApplicationDelegateAdaptor(Delegate.self) var delegate
    @StateObject var model=Deck()
    var body: some Scene {
        Window("听碟",id:"player"){Player(deck:model)}
            .windowStyle(.hiddenTitleBar).defaultSize(width:842,height:645)
            .commands{CommandGroup(replacing:.newItem){Button("刷新光盘"){model.refresh(true)}.keyboardShortcut("r")
                Button("切换歌词与曲目"){if !model.lyrics.full{model.lyrics.showing.toggle()}}.keyboardShortcut("l")
                Button("桌面歌词"){model.toggleSubtitle()}.keyboardShortcut("l",modifiers:[.command,.shift])}}
        MenuBarExtra("听碟",systemImage:"opticaldisc"){BarControls(deck:model)}
    }
}
