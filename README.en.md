<p align="center"><img src="docs/icon.png" width="104" alt="TingDisc"></p>

<h1 align="center">TingDisc · 听碟</h1>

<p align="center">A native audio CD player for Apple Silicon Macs.<br>Play directly from the disc with album artwork, synced lyrics and on-device translation.</p>
<p align="center"><a href="README.md">简体中文</a> · <a href="#build-and-play">Build</a> · <a href="autoplay/README.md">Autoplay</a> · <a href="LICENSE">MIT</a></p>

![TingDisc displaying a fictional album with bilingual lyrics](docs/player.png)

*Preview rendered with fictional artwork, songs and lyrics. The player UI is in Simplified Chinese.*

## Build and play

Requires an Apple Silicon Mac, macOS 14 or later and a drive that exposes audio CDs as `cddafs` volumes. Use recent Xcode or Command Line Tools with the macOS 26.4 or newer SDK. The build uses Swift, SwiftUI and AVFoundation. No package manager is needed.

```sh
git clone https://github.com/1yAij/TingDisc.git
cd TingDisc
export BUILD="$(mktemp -d /private/tmp/TingDisc-build.XXXXXXXX)"
./build.sh && open "$BUILD/听碟.app"
```

To keep the locally signed, unnotarized build, quit the app and move it from the temporary folder printed by the script to `~/Applications`. Allow access to removable volumes when prompted. Insert an audio CD, switch to **曲目** and select a track. [Autoplay](autoplay/README.md) is optional.

| Control | Action |
| --- | --- |
| Space / ← / → | Play or pause / previous / next |
| ⌘L / ⇧⌘L | Switch tracks and lyrics / toggle floating lyrics |
| Cover | Toggle the slide-out spinning disc |
| 双语 | Toggle Chinese translations |
| 退盘 | Stop playback and request ejection |

## Disc matching

When several releases share a disc ID, TingDisc checks the artist and track order. Different titles within one release group and recognized edition suffixes require a complete match of recording IDs in sequence. TingDisc prefers official releases and front artwork. If metadata conflicts, it keeps the original track names until you choose.

Click **选择版本** at the bottom of the main window to compare barcodes, countries, dates and edition notes. Hover over a release to preview its tracks. Selection updates the metadata without interrupting playback. Choose **自动选择** to clear a manual choice. Offline mode uses cached options and artwork only.

Manual choices are stored locally by MusicBrainz Disc ID. Identical disc layouts share a choice and cannot establish an exact pressing or authenticity.

Transient network failures trigger up to two retries per request, normally after 2 and 5 seconds. Changing tracks cancels pending lyric lookups. If a refresh fails, previously cached album information stays visible.

## What stays on your Mac

TingDisc reads virtual AIFF tracks from the disc in natural order, without ripping or importing audio. It can hand tracks to NetEase Cloud Music, which manages its own playback and caching. If the drive disconnects unexpectedly, keep TingDisc open and reconnect the same identifiable disc within ten minutes to try resuming.

Online lookups are on by default. MusicBrainz receives the disc ID, Cover Art Archive receives a release ID, and LRCLIB receives song metadata. Choose **仅离线使用** in settings to stop new lookups. Previously cached metadata, covers and lyrics can still be used. Imported timed LRC files are supported.

English-to-Simplified-Chinese translation runs locally on macOS 26 or later with the English (US) and Simplified Chinese language packs installed. Existing translations take priority. Machine translations can miss context. Only timed lyrics follow the playhead.

## Development

See the [build and test notes](README.md#源码与测试). Tests use synthetic silent tracks. When filing a [bug report](https://github.com/1yAij/TingDisc/issues), include your macOS version, drive model and steps to reproduce. Omit audio, lyrics, serial numbers and personal paths.

[MIT](LICENSE) covers the project code. Third-party recordings, artwork and lyrics remain the property of their respective rights holders.
