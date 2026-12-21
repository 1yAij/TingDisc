<p align="center"><img src="docs/icon.png" width="104" alt="听碟"></p>

<h1 align="center">听碟 · TingDisc</h1>

<p align="center"><strong>把 CD 放进光驱，在 Mac 上边听边看双语歌词。</strong><br>Native audio CD playback for Apple Silicon Macs.</p>

<p align="center"><a href="README.en.md">English</a> · <a href="#快速开始">快速开始</a> · <a href="autoplay/README.md">插盘自动播放</a> · <a href="#源码与测试">开发</a> · <a href="LICENSE">MIT</a></p>

![听碟的唱片视图与中英文同步歌词](docs/player.png)

<p align="center"><sub>使用真实 SwiftUI 界面渲染。预览中的唱片、封面及歌词均为演示内容。</sub></p>

## 为什么用听碟

| | |
| --- | --- |
| 直接播放 | 从 macOS 的 `cddafs` 卷按曲号读取虚拟 AIFF，无需抓轨或导入音乐资料库。 |
| 认出唱片 | 用光盘目录匹配专辑、歌手和封面。可切换静态封面与旋转唱片。 |
| 跟着歌词听 | 同步高亮、点击跳转、桌面与全屏歌词。支持在本机将英文逐行译为简体中文。 |
| 控制光驱 | 支持插盘自动播放、菜单栏控制、占用检测、意外断线续播和退盘。 |

## 快速开始

需要 Apple Silicon Mac、macOS 14 或更新版本，以及能识别音乐 CD 的光驱。请安装包含 macOS 26.4 或更新 SDK 的 Xcode 或 Command Line Tools。构建不依赖 Homebrew 或第三方 Swift 包。

```sh
git clone https://github.com/1yAij/TingDisc.git
cd TingDisc
export BUILD="$(mktemp -d /private/tmp/TingDisc-build.XXXXXXXX)"
./build.sh && open "$BUILD/听碟.app"
```

1. 放入音乐 CD，允许访问可移动卷。在「曲目」点击一首歌，用空格暂停或继续。
2. 想长期使用，先退出应用，将脚本最后打印的 `听碟.app` 从临时目录移到 `~/Applications/`。构建使用本地签名，未经公证。
3. 想插盘即播，可按[自动播放指南](autoplay/README.md)安装可选的用户级 LaunchAgent。手动播放不依赖后台服务。

> 自动翻译需要 macOS 26 或更新版本和英中语言包。在线匹配默认开启，可以在播放设置中选择「仅离线使用」。

## 日常操作

- 打开「听碟」。若系统询问可移动卷访问权限，请允许读取光盘。
- 安装可选服务后，在右下角「插盘时」选「用听碟播放」。下次插入 CD 后自动打开并播放。已插盘时可点击任意曲目。也可以选网易云音乐或不自动播放。
- 空格暂停或继续，左右方向键切歌。播放键左侧的箭头菜单可选顺序、单曲循环、整盘循环或随机。暂停保留音轨，方块按钮停止并释放音轨。播放结束时会停止。
- 顶部小窗口按钮可切换悬浮迷你播放器。菜单栏光盘图标支持切歌、暂停、显示窗口和退盘。应用在播放期间向系统「正在播放」提供曲目信息并注册媒体控制，其他媒体应用可能接管按键。关闭主窗口即退出。
- 右上角滑杆按钮显示音源规格和当前光驱连接期间的累计读取字节、重试数、错误数。它们无法判断音频是否完全无损。输出选择只对听碟生效。切换设备可能短暂停顿。选择「跟随系统」恢复默认输出。
- 「退盘」先确认，再停止播放并请求系统弹出。安装自动播放助手后会额外检查占用。如果网易云音乐占用该卷，会请求它正常退出。其他占用会提示处理，不强制卸载。光驱已经离线时无法通过软件退盘。
- 右侧「用网易云音乐打开」仅将本次排序好的音轨路径交给网易云。该播放器的缓存与队列行为由它自身决定。

## 封面与双语

封面默认完整正立显示。点击封面可在普通封面和侧边露出唱片的视图之间切换。只有唱片旋转，人物和文字始终保持正立。应用会记住上次选择。

「自动翻译英文歌词」默认启用。应用识别到英文歌词后用 Apple Translation 的本地语言资源翻译，保留原文、原有时间标签和已有的人工译文。原文和译文分别缓存，切歌时取消未完成的任务。译文只在本机生成，不向网络翻译服务发送歌词。仅离线使用时也可翻译已缓存的歌词。

- 右下角「双语」控制中文显示。歌词「…」菜单可以关闭自动翻译，或手动尝试翻译未被识别为英文的当前歌词。
- 自动翻译需要 macOS 26 或更新版本，并在「系统设置 → 通用 → 语言与地区 → 翻译语言」下载英语（美国）和中文（普通话，简体）。若本地翻译不可用，仍可看原文或导入译文。
- 译文位于 ~/Library/Caches/local.tingdisc.player/Lyrics/zh-Hans-v1/。系统可能清理缓存，再次播放时会补译。
- 机器翻译按行进行，俚语、双关、专名和上下文可能不够准确。数字、拟声词等若未产生中文则保留原文。需要纠正时可导入有对应时间戳的译文。

## 同步歌词

- 右侧「歌词」与「曲目」可随时切换，快捷键为 ⌘L。切回曲目即可选择曲目或用网易云音乐打开。首次使用默认显示歌词。
- 加载有时间轴的歌词后，当前行会高亮并随播放滚动。点某一行跳到对应位置，暂停时跳转会保持暂停。纯文本歌词只能手动滚动。
- 歌词底部的气泡按钮或 ⇧⌘L 切换桌面歌词，可拖动窗口。用双箭头进入全屏歌词，按 Esc 或再次点击箭头退出。
- 在「…」菜单可以把歌词时间提前或延后，每次 0.2 秒，最多 10 秒。设置按光盘与音轨保存，可以恢复原时间轴。
- 「…」可重新查询在线歌词，或为当前曲目导入 UTF-8 编码的 LRC 或带时间戳的 TXT。相同时间码的多行自动合并显示。也可以导入已有译文的 LRC，按相近的时间戳配对，误差上限 0.25 秒。若导入人工译文，时间戳匹配的行优先显示人工译文。重新匹配成功后会替换该曲的本地歌词缓存，请保留自己的 LRC 源文件。
- 在线模式用当前曲名和主要歌手向 [LRCLIB](https://lrclib.net/docs) 查询歌词。没有精确匹配时也会尝试包含专辑名的查询。按歌手、歌名、专辑、曲长和时间轴筛选。数据来源为社区，不保证完整或逐句准确。应用不上传音频。缓存位于 ~/Library/Caches/local.tingdisc.player/Lyrics/，系统可能回收。仅离线使用时不会查询网络，已有缓存和本地导入仍能用。

## 唱片资料与隐私

默认开启在线匹配。对具有完整单会话音频目录的 CD，应用读取光盘 .TOC.plist，根据曲目起始扇区和导出区计算 [MusicBrainz Disc ID](https://musicbrainz.org/doc/Disc_ID_Calculation)，向 [MusicBrainz](https://musicbrainz.org/doc/MusicBrainz_API) 发送唱片编号。向 [Cover Art Archive](https://musicbrainz.org/doc/Cover_Art_Archive/API) 发送发行版编号获取封面，封面请求可能重定向到 Internet Archive。服务会收到网络请求所需的信息，如 IP 地址。不会发送本机文件路径和音频。

**一张 CD 有多个版本时**，听碟默认核对主艺人和曲目顺序。对于同一发行组中的不同专辑名，或仅差 Deluxe、Special、Expanded 等版本后缀的专辑，只有每轨录音编号齐全且依次相同，才会自动匹配。优先采用正式发行和有正面封面的记录。若信息冲突，听碟会保留原曲名，等你选择。

在主窗口底部点 **选择版本**，可以对照唱片盒上的条形码、发行地区、年份和版本说明。鼠标悬停可查看曲目表。点选后立即更新曲名和封面，播放继续。再次点 **自动选择** 可清除手动选择。离线时可选已缓存的版本，封面也需要本机已有缓存。

选择按 MusicBrainz Disc ID 保存在本机。目录完全相同的两张盘会共用选择。仅凭光盘目录无法确认具体压片版本或真伪。混合数据盘可能无法匹配。没有封面也能播放。

**网络暂时中断时**，专辑、封面和歌词请求各自最多自动重试两次，通常间隔 2 秒和 5 秒。切歌会取消上一首的歌词查询，换盘或切换到离线模式会取消相应查询。未收录的唱片和冲突记录不会反复查询。可以用顶部刷新按钮重新匹配专辑，或在歌词空白页点「重试在线匹配」。

文字资料与封面存放于 ~/Library/Caches/local.tingdisc.player/Albums/，系统可清理缓存。「仅离线使用」停止新的在线查询，仍可使用已有缓存。不会改写原始 CD、Apple 音乐资料库或音乐文件。

## 播放与恢复

开始播放前检查其他常用播放器是否占用音轨。播放或暂停时每 2 秒复查。如果同一个外部播放器连续两次持有 CD 文件，听碟会停止并释放自己的句柄，保留进度。它不会自动退出其他软件。关闭占用后可点「继续上次播放」。此判断基于打开的文件，暂停但仍持有文件的播放器也算占用。

距曲末约 8 秒时，应用尝试将下一首的光盘文件排入同一音频引擎。此时可同时看到两个只读文件句柄。若光驱响应过慢或排队未成功，则在曲末重新打开下一轨，可能有短暂停顿。切歌、停止和退盘会取消旧队列。

意外掉线后，应用在内存中保留曲号和进度 10 分钟。保持听碟打开，重新连接同一张盘。自动模式在再次收到插盘事件后尝试恢复，手动模式可点「继续上次播放」。主动停止、正常退盘、退出应用或没有可核对的曲目表时不提供这项保证。此功能不修复硬件故障。

## 源码与测试

- Model.swift 负责光盘检测、顺序、音频队列、恢复和安全退盘。
- Metadata.swift 负责 MusicBrainz 和封面查询、本地缓存。
- Lyrics.swift 和 LyricView.swift 负责歌词匹配、缓存、时间轴、同步滚动及桌面显示。
- LocalTranslation.swift 处理本机翻译与独立缓存。WarmLyrics.swift 是可选工具，用于预翻译听碟现有缓存。
- System.swift 负责光驱计数、Core Audio 输出及系统媒体控制。
- Player.swift 和 Controls.swift 包含主窗口、迷你播放器、菜单栏和播放设置。Icon.swift 生成图标。
- autoplay/ 包含可选的用户级服务和模拟测试。MusicOnInsert.swift 可在插盘时请求刚启动的 Apple「音乐」正常退出，默认不启用。详见[自动播放指南](autoplay/README.md)。
- Tests.swift 测试合成静音，不读取实体 CD 音频。临时文件在正常结束时自动清理。

完成快速开始中的构建后，在同一个终端中运行以下测试。音频测试需要可用的输出设备。

```sh
swiftc -swift-version 5 -target arm64-apple-macosx14.0 Model.swift Metadata.swift System.swift Lyrics.swift LocalTranslation.swift Tests.swift -o "$BUILD/Tests"
"$BUILD/Tests"
swiftc MusicOnInsert.swift -o "$BUILD/music-on-insert"
"$BUILD/music-on-insert" --test
python3 -I autoplay/test.py
```

若要在本机批量补译已缓存的曲目，可以在以上构建命令后运行以下命令。无需插盘。

```sh
swiftc -swift-version 5 -target arm64-apple-macosx14.0 Metadata.swift Lyrics.swift LocalTranslation.swift WarmLyrics.swift -o "$BUILD/WarmLyrics"
"$BUILD/WarmLyrics"
```

## 反馈与贡献

欢迎通过 [Issues](https://github.com/1yAij/TingDisc/issues) 提交问题或功能建议。光驱相关问题请附上 macOS 版本、光驱型号、连接方式、可复现步骤，以及光盘是否还在访达中。请移除序列号、个人路径和完整歌词，无需附上音轨。

如需卸载，请先按[指南](autoplay/README.md)移除自行安装的可选服务，再退出应用并将它移到废纸篓。

## 许可证

本项目代码采用 [MIT](LICENSE) 许可证。第三方录音、封面与歌词的权利归各自权利人所有。

## 相关项目

[nakagaw/cd-player](https://github.com/nakagaw/cd-player) 使用虚拟 AIFF，提供菜单栏控制。 [ylau674/CD-player](https://github.com/ylau674/CD-player) 直接读取光驱原始设备。听碟未包含这些项目的源码或二进制文件。
