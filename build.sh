#!/bin/zsh
set -eu
cd "$(dirname "$0")"
BUILD=${BUILD:-$(mktemp -d /private/tmp/TingDisc-build.XXXXXXXX)}
APP="$BUILD/听碟.app"
mkdir -p "$BUILD/AppIcon.iconset" "$APP/Contents/MacOS" "$APP/Contents/Resources"
plutil -lint Info.plist
cp Info.plist "$APP/Contents/"
swift -module-cache-path "$BUILD/cache" Icon.swift "$BUILD/AppIcon.iconset"
iconutil -c icns "$BUILD/AppIcon.iconset" -o "$APP/Contents/Resources/AppIcon.icns"
swiftc -module-cache-path "$BUILD/cache" -swift-version 5 -target arm64-apple-macosx14.0 -O Model.swift Metadata.swift System.swift Lyrics.swift LocalTranslation.swift LyricView.swift Player.swift Controls.swift -o "$APP/Contents/MacOS/TingDisc"
codesign --force --sign - "$APP"
codesign --verify --deep --strict "$APP"
echo "$APP"
