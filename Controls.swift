import SwiftUI
import AppKit

struct Details:View{
    @ObservedObject var deck:Deck
    @ObservedObject var words:Lyrics
    var body:some View {
        VStack(alignment:.leading,spacing:13){
            Text("播放与光驱").font(.title3.bold())
            Picker("声音输出",selection:Binding(get:{deck.output},set:deck.changeOutput)){
                ForEach(deck.outputs){o in Text(o.name).tag(o.id)}
            }.disabled(deck.working)
            Picker("播放方式",selection:Binding(get:{deck.order},set:deck.setOrder)){
                ForEach(Deck.Order.allCases,id:\.self){o in Text(o.rawValue).tag(o)}
            }.disabled(deck.working)
            Divider()
            Toggle("显示唱片与封面",isOn:$words.recordView).toggleStyle(.switch)
            Toggle("自动翻译英文歌词",isOn:Binding(get:{words.autoChinese},set:words.setAutomatic)).toggleStyle(.switch)
            Text("在本机生成简体中文译文。已有的译文会保留。").font(.caption).foregroundStyle(.secondary)
            Toggle("仅离线使用",isOn:Binding(get:{deck.offline},set:deck.setOffline)).toggleStyle(.switch)
            Text(deck.offline ? "只读取光盘和本机已缓存的曲名、封面与歌词。":"用唱片编号向 MusicBrainz 匹配曲目，向 Cover Art Archive 查询封面。用曲名和歌手向 LRCLIB 查询歌词。不上传音频。").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            if let a=deck.album,!deck.offline,let url=URL(string:"https://musicbrainz.org/release/"+a.release){
                if let count=a.matchedReleases,count>1 {
                    Text("有 \(count) 个发行版本的曲目一致。封面来自参考版本，具体压片版本待确认。")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
                }
                Link("查看 MusicBrainz 参考版本 ↗",destination:url)
            }
            Divider()
            Text(deck.hardware.name.isEmpty ? "未检测到光驱":deck.hardware.name).font(.headline)
            Text(deck.driveState).foregroundStyle(.secondary)
            if !deck.hardware.name.isEmpty {
                HStack {
                    Text("读取 \(String(format:"%.1f",Double(deck.hardware.bytes)/1e6)) MB")
                    Spacer()
                    Text("重试 \(deck.hardware.retries)   错误 \(deck.hardware.errors)")
                }.monospacedDigit()
                Text("当前光驱连接期间的累计统计").font(.caption).foregroundStyle(.secondary)
            }
            if !deck.songs.isEmpty {
                Text("音源   CD-DA  /  44.1 kHz  /  16 bit  /  立体声").font(.caption).foregroundStyle(.secondary)
            }
        }.padding(20).frame(width:340).onAppear{deck.refreshHardware()}
    }
}
struct Mini:View{
    @ObservedObject var deck:Deck
    var body:some View{
        VStack(spacing:10) {
            HStack(spacing:5){
                if let art=deck.cover {
                    Image(nsImage:art).resizable().frame(width:56,height:56).clipShape(RoundedRectangle(cornerRadius:9))
                }else{Image(systemName:"opticaldisc").font(.largeTitle).frame(width:56,height:56)}
                VStack(alignment:.leading,spacing:5){
                    Text(deck.title(deck.current)).lineLimit(1).font(.headline)
                    Text(deck.chosen==nil ? deck.driveState:deck.artist(deck.current)).font(.caption).foregroundStyle(muted).lineLimit(1)
                }.padding(.leading,6)
                Spacer(minLength:0)
                Group{
                    Action(icon:"backward.end.fill",label:"上一首"){deck.previous()}
                    Action(icon:deck.playing ? "pause.fill":"play.fill",label:"播放或暂停",active:true,size:19,key:.space){deck.toggle()}
                    Action(icon:"forward.end.fill",label:"下一首"){deck.advance()}.disabled(!deck.canNext)
                }.disabled(deck.working || deck.chosen==nil)
                Action(icon:"eject.fill",label:"退盘",size:13){deck.showEject=true}.disabled(deck.working || deck.disc==nil)
                Action(icon:"pip.exit",label:"回到完整窗口"){deck.mini=false}
            }
            ProgressView(value:deck.progress,total:max(deck.duration,1)).progressViewStyle(.linear)
        }.padding(.horizontal,15).frame(minWidth:440,maxWidth:.infinity,minHeight:104,maxHeight:.infinity)
    }
}
struct BarControls:View{
    @ObservedObject var deck:Deck
    func show(){
        NSApplication.shared.activate(ignoringOtherApps:true)
        if let w=NSApplication.shared.windows.first(where:{$0.title=="听碟" || $0.identifier?.rawValue=="player"}){
            w.deminiaturize(nil);w.makeKeyAndOrderFront(nil)
        }
    }
    var body:some View{
        Text(deck.chosen==nil ? deck.driveState:deck.title(deck.current)+" · "+deck.artist(deck.current))
        if deck.chosen != nil{Text(clockText(deck.progress)+" / "+clockText(deck.duration))}
        Divider()
        Group {
            Button(deck.playing ? "暂停":"播放"){deck.toggle()}
            Button("上一首"){deck.previous()}
            Button("下一首"){deck.advance()}.disabled(!deck.canNext)
            Button("停止并释放光盘"){deck.stop()}
        }.disabled(deck.songs.isEmpty || deck.working)
        Button("退盘…"){show();deck.showEject=true}.disabled(deck.disc==nil || deck.working)
        Divider()
        Button("显示听碟"){show()}
        Button("桌面歌词"){deck.toggleSubtitle()}
        Button(deck.mini ? "完整窗口":"迷你播放"){show();deck.mini.toggle()}
        Button("退出听碟"){NSApplication.shared.terminate(nil)}
    }
}

struct EditionPicker:View {
    @ObservedObject var deck:Deck
    let choices:Editions

    var body:some View {
        VStack(alignment:.leading,spacing:12){
            HStack {
                Text("选择版本").font(.title3.bold())
                Spacer()
                Text("MusicBrainz · \(choices.options.count) 个版本").font(.caption).foregroundStyle(.secondary)
            }
            Text("按光盘记住选择，切换版本不会中断播放。")
                .font(.callout).foregroundStyle(.secondary)
            if let first=choices.options.first {
                Button{deck.chooseRelease(nil,discID:first.id)} label:{
                    HStack(spacing:10){
                        Image(systemName:"sparkles").foregroundStyle(amber)
                        VStack(alignment:.leading,spacing:3){
                            Text("自动选择").fontWeight(.semibold)
                            Text(choices.automatic?.title ?? "版本有差异，保留原曲名，等待手动选择")
                                .font(.caption).foregroundStyle(.secondary).lineLimit(2)
                        }
                        Spacer()
                        if deck.pinnedRelease==nil {Image(systemName:"checkmark").foregroundStyle(amber)}
                    }.padding(10).background(amber.opacity(0.09),in:RoundedRectangle(cornerRadius:9))
                }.buttonStyle(.plain)
            }
            Divider()
            ScrollView {
                VStack(spacing:6){
                    ForEach(choices.options,id:\.release){ option in
                        row(option)
                    }
                }.padding(.trailing,6)
            }.frame(maxHeight:326)
        }.padding(18).frame(width:420).preferredColorScheme(.dark)
    }
    private func row(_ option:Album)->some View {
        let selected=deck.pinnedRelease==option.release
        let titles=option.tracks.map(\.title)
        return Button{deck.chooseRelease(option.release,discID:option.id)} label:{
            HStack(alignment:.top,spacing:10){
                Image(systemName:selected ? "checkmark.circle.fill":"circle")
                    .foregroundStyle(selected ? amber:muted).padding(.top,2)
                VStack(alignment:.leading,spacing:4){
                    Text(option.title).fontWeight(.semibold).lineLimit(2)
                    Text(option.artist).lineLimit(1)
                    Text(option.details.isEmpty ? "ID · "+String(option.release.prefix(8)):option.details)
                        .font(.caption).monospacedDigit().foregroundStyle(amber).fixedSize(horizontal:false,vertical:true)
                    Text(titles.prefix(3).joined(separator:" · ")).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer(minLength:0)
            }.padding(10).background(selected ? amber.opacity(0.12):Color.white.opacity(0.05),in:RoundedRectangle(cornerRadius:9))
        }.buttonStyle(.plain).help(titles.joined(separator:"\n")+"\nMusicBrainz · "+option.release)
    }
}
