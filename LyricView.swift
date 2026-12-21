import SwiftUI
import AppKit
import UniformTypeIdentifiers

extension Deck {
    var lyricKey:LyricKey? {
        guard let chosen,let key else{return nil}
        let credit=album?.tracks.indices.contains(current)==true ? album?.tracks[current]:nil
        return LyricKey(disc:key.id,track:current+1,title:credit?.title ?? chosen.title,
                        artist:credit?.artist ?? "",album:album?.groupTitle ?? albumName,seconds:chosen.seconds)
    }
    var lyricIndex:Int? {lyrics.sheet?.position(at:(dragging ?? progress)-lyrics.offset)}
    func jumpToLine(_ line:Line){
        guard !working,lyrics.sheet?.timed==true else{return}
        seek(max(0,min(duration-0.05,line.time+lyrics.offset)))
    }
    func bringLyrics(){
        lyrics.showing=true
        if mini {mini=false}
    }
    func lyricScreen(){
        guard let w=NSApp.windows.first(where:{$0.identifier?.rawValue=="player" || $0.title=="听碟"}) else{return}
        lyrics.showing=true
        if lyrics.full{
            lyrics.full=false
            if w.styleMask.contains(.fullScreen){w.toggleFullScreen(nil)}
        }else{
            lyrics.full=true
            if !w.styleMask.contains(.fullScreen){w.toggleFullScreen(nil)}
        }
    }
    func toggleSubtitle(){
        if let panel=subtitleWindow{
            panel.orderOut(nil);panel.contentView=nil;subtitleWindow=nil;lyrics.floating=false
            return
        }
        let screen=NSApp.keyWindow?.screen ?? NSScreen.main
        let visible=screen?.visibleFrame ?? CGRect(x:0,y:0,width:1200,height:800)
        let width=min(780,visible.width-50)
        let area=NSRect(x:visible.midX-width/2,y:visible.minY+48,width:width,height:108)
        let panel=NSPanel(contentRect:area,styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        panel.title="听碟桌面歌词"
        panel.isFloatingPanel=true;panel.hidesOnDeactivate=false;panel.level = .floating
        panel.isMovableByWindowBackground=true;panel.isOpaque=false;panel.backgroundColor = .clear
        panel.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary,.ignoresCycle]
        panel.isReleasedWhenClosed=false
        panel.contentView=NSHostingView(rootView:Subtitle(deck:self,words:lyrics))
        subtitleWindow=panel;lyrics.floating=true;panel.orderFrontRegardless()
    }
    func importLyrics(translation:Bool){
        guard let key=lyricKey else{return}
        let panel=NSOpenPanel()
        panel.title=translation ? "为当前曲目导入译文 LRC":"导入当前曲目的 LRC 歌词"
        panel.allowedContentTypes=[UTType(filenameExtension:"lrc") ?? .plainText,.plainText]
        panel.canChooseDirectories=false;panel.allowsMultipleSelection=false
        panel.begin{ [weak self] answer in
            guard let self,answer == .OK,let url=panel.url else{return}
            guard !(self.disc.map{url.path.hasPrefix($0.root.path+"/")} ?? false),["lrc","txt"].contains(url.pathExtension.lowercased()),
                  let size=try? url.resourceValues(forKeys:[.fileSizeKey]).fileSize,size<350000,
                  let d=try? Data(contentsOf:url) else{self.lyrics.error="请选择小于 350 KB 的 LRC 或 TXT 歌词。";return}
            self.lyrics.attach(d,translation:translation,for:key)
        }
    }
}

struct Subtitle:View {
    @ObservedObject var deck:Deck
    @ObservedObject var words:Lyrics
    var body:some View{
        let line=deck.lyricIndex.flatMap{words.sheet?.lines[$0]}
        HStack(spacing:9){
            Image(systemName:"line.3.horizontal").foregroundStyle(muted).padding(.leading,9).help("拖动窗口调整位置")
            VStack(spacing:4){
                Text(line?.text ?? deck.title(deck.current)).font(.system(size:25,weight:.bold)).foregroundStyle(.white)
                    .lineLimit(2).minimumScaleFactor(0.6)
                if let second=line?.translation,words.bilingual{
                    Text(second).font(.system(size:16,weight:.medium)).foregroundStyle(amber).lineLimit(2).minimumScaleFactor(0.65)
                }else if line==nil {
                    Text(words.sheet?.timed==true ? deck.artist(deck.current):words.state).font(.callout).foregroundStyle(muted)
                }
            }.multilineTextAlignment(.center).frame(maxWidth:.infinity)
                .animation(.easeInOut(duration:0.2),value:line?.id)
            Button{deck.toggleSubtitle()}label:{Image(systemName:"xmark.circle.fill").font(.title3).foregroundStyle(muted)}
                .buttonStyle(.plain).accessibilityLabel("关闭桌面歌词").padding(.trailing,9)
        }.padding(9).frame(maxWidth:.infinity,maxHeight:.infinity)
        .background(Color.black.opacity(0.79),in:RoundedRectangle(cornerRadius:20))
        .overlay(RoundedRectangle(cornerRadius:20).stroke(.white.opacity(0.16))).padding(3)
    }
}
struct LyricLineView:View{
    let line:Line
    let current:Bool
    let distance:Int
    let bilingual:Bool
    let big:Bool
    let timed:Bool
    var body:some View{
        VStack(alignment:.leading,spacing:6){
            Text(line.text).font(.system(size:big ? 33:21,weight:.bold,design:.rounded))
                .lineSpacing(big ? 5:2)
            if bilingual,let text=line.translation{
                Text(text).font(.system(size:big ? 23:15,weight:.medium)).foregroundStyle(current ? amber:.white.opacity(0.86))
            }
        }.multilineTextAlignment(.leading).fixedSize(horizontal:false,vertical:true)
        .foregroundStyle(Color.white).frame(maxWidth:.infinity,alignment:.leading)
        .opacity(!timed ? 0.90:current ? 1:(distance<2 ? 0.55:0.34))
        .scaleEffect(current || !timed ? 1:0.91,anchor:.leading)
        .padding(.vertical,big ? 14:9).contentShape(Rectangle())
        .animation(.easeInOut(duration:0.24),value:current)
    }
}
struct LyricScroll:View {
    @ObservedObject var deck:Deck
    @ObservedObject var words:Lyrics
    let sheet:Sheet
    let big:Bool
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    var body:some View{
        let active=deck.lyricIndex ?? -1
        GeometryReader{g in
            ScrollViewReader{reader in
                ScrollView{
                    LazyVStack(alignment:.leading,spacing:2){
                        ForEach(sheet.lines){line in
                            let content=LyricLineView(line:line,current:line.id==active,distance:abs(line.id-active),bilingual:words.bilingual,big:big,timed:sheet.timed)
                            if sheet.timed{
                                Button{deck.jumpToLine(line)}label:{content}
                                    .buttonStyle(.plain).id(line.id).disabled(deck.working)
                                    .help("跳转到 "+clockText(line.time+words.offset))
                            }else{content.id(line.id)}
                        }
                    }.padding(.horizontal,big ? 38:24).padding(.vertical,sheet.timed ? g.size.height*0.44:22)
                }.scrollIndicators(.hidden)
                .mask(LinearGradient(stops:[.init(color:.clear,location:0),.init(color:.black,location:0.11),.init(color:.black,location:0.89),.init(color:.clear,location:1)],startPoint:.top,endPoint:.bottom))
                .onChange(of:active,initial:true){old,next in
                    guard sheet.timed else{return}
                    withAnimation(reduceMotion || old==next ? nil:.easeInOut(duration:0.36)){
                        reader.scrollTo(max(0,next),anchor:.center)
                    }
                }
                .onChange(of:sheet.bilingual){_,_ in
                    if sheet.timed {reader.scrollTo(max(active,0),anchor:.center)}
                }
                .onChange(of:words.bilingual){_,_ in
                    if sheet.timed {reader.scrollTo(max(active,0),anchor:.center)}
                }
            }
        }
    }
}
struct LyricPane:View{
    @ObservedObject var deck:Deck
    @ObservedObject var words:Lyrics
    var big=false
    var menu:some View {
        Menu{
            Toggle("自动翻译为简体中文",isOn:Binding(get:{words.autoChinese},set:words.setAutomatic))
            if words.sheet?.bilingual==true{Toggle("显示双语",isOn:$words.bilingual)}
            Button("翻译当前歌词"){words.bilingual=true;words.translateIfNeeded(force:true)}
                .disabled(words.sheet==nil || words.translating)
            if !words.translationState.isEmpty{Text(words.translationState)}
            Divider()
            if words.sheet?.timed==true{
                Button("歌词提前 0.2 秒"){words.adjust(-0.2)}
                Button("歌词延后 0.2 秒"){words.adjust(0.2)}
                Button("恢复原时间轴"){words.adjust(nil)}
                Divider()
            }
            Button("导入 LRC 歌词…"){deck.importLyrics(translation:false)}
            Button("导入对应的译文 LRC…"){deck.importLyrics(translation:true)}.disabled(words.sheet?.timed != true)
            if !deck.offline{
                Divider()
                Button("重新匹配在线歌词"){words.load(deck.lyricKey,offline:false,retry:true)}.disabled(words.loading)
            }
        }label:{Image(systemName:"ellipsis.circle").font(.title3).frame(width:28,height:28)}
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().accessibilityLabel("歌词选项").help("时间校准、双语与本地歌词")
    }
    var body:some View{
        VStack(spacing:0){
            if let sheet=words.sheet {
                LyricScroll(deck:deck,words:words,sheet:sheet,big:big).id(words.revision)
            }else{
                Spacer()
                VStack(spacing:13){
                    if words.loading{ProgressView().controlSize(.small)}
                    else{Image(systemName:"quote.bubble").font(.system(size:34,weight:.light)).foregroundStyle(amber)}
                    Text(words.state).font(.headline).multilineTextAlignment(.center)
                    if !words.loading{
                        if !deck.offline,let key=deck.lyricKey,!key.artist.isEmpty {
                            Button("重试在线匹配"){words.load(key,offline:false,retry:true)}
                        }
                        Button("导入 LRC 歌词…"){deck.importLyrics(translation:false)}.disabled(deck.lyricKey==nil)
                    }
                }.padding()
                Spacer()
            }
            HStack(spacing:7){
                if let s=words.sheet{
                    Text(s.timed ? "同步":"纯文本").foregroundStyle(amber).fixedSize()
                    Text(!words.translationState.isEmpty ? words.translationState:(words.offset==0 || !s.timed ? (words.translated ? "本机翻译":s.source):String(format:"%+.1f 秒",words.offset)))
                        .lineLimit(1).foregroundStyle(muted).help(words.translationState.isEmpty ? s.source:words.translationState)
                }else{Text(deck.offline ? "离线":"LRCLIB").foregroundStyle(muted)}
                Spacer(minLength:2)
                if words.sheet?.bilingual==true {
                    Button{words.bilingual.toggle()}label:{
                        Text("双语").font(.system(size:12,weight:.semibold)).padding(.horizontal,9).padding(.vertical,4)
                            .foregroundStyle(words.bilingual ? amber:muted)
                            .background(words.bilingual ? amber.opacity(0.16):Color.white.opacity(0.07),in:Capsule())
                    }.buttonStyle(.plain).help("显示或隐藏中文译文")
                }
                Action(icon:"captions.bubble",label:"桌面歌词",active:words.floating){deck.toggleSubtitle()}
                Action(icon:big ? "arrow.down.right.and.arrow.up.left":"arrow.up.left.and.arrow.down.right",label:big ? "退出全屏歌词":"全屏歌词"){deck.lyricScreen()}
                menu
            }.font(.caption).padding(.horizontal,16).frame(height:46)
        }
    }
}
struct Immersive:View{
    @ObservedObject var deck:Deck
    var body:some View{
        GeometryReader{g in
            HStack(spacing:32){
                VStack(spacing:24){
                    if let cover=deck.cover {
                        Image(nsImage:cover).resizable().scaledToFit().clipShape(RoundedRectangle(cornerRadius:20))
                            .shadow(color:.black.opacity(0.32),radius:20,y:12)
                            .frame(maxHeight:g.size.height*0.50)
                    }else{CompactDisc(loaded:true,spinning:deck.playing).frame(maxHeight:g.size.height*0.48)}
                    VStack(spacing:7){
                        Text(deck.title(deck.current)).font(.system(size:26,weight:.bold)).lineLimit(2)
                        Text(deck.artist(deck.current)).font(.title3).foregroundStyle(muted).lineLimit(2)
                    }.multilineTextAlignment(.center)
                    HStack(spacing:24){
                        Action(icon:"backward.end.fill",label:"上一首",size:22,key:.leftArrow){deck.previous()}
                        Action(icon:deck.playing ? "pause.fill":"play.fill",label:"播放或暂停",active:true,size:28,key:.space){deck.toggle()}
                        Action(icon:"forward.end.fill",label:"下一首",size:22,key:.rightArrow){deck.advance()}.disabled(!deck.canNext)
                    }.disabled(deck.working)
                    Text(clockText(deck.progress)+"  /  "+clockText(deck.duration)).monospacedDigit().foregroundStyle(muted)
                }.frame(width:g.size.width*0.32)
                LyricPane(deck:deck,words:deck.lyrics,big:true)
            }.padding(.horizontal,g.size.width*0.055).padding(.vertical,28)
        }.frame(minWidth:790,minHeight:618)
    }
}
