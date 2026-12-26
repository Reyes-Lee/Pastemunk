#!/bin/bash
# 編譯出 build/ClipShot.app
set -euo pipefail
cd "$(dirname "$0")"
APP=build/ClipShot.app
rm -rf "$APP" && mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
swiftc -O -target "$(uname -m)-apple-macos13.0" Sources/*.swift -o "$APP/Contents/MacOS/ClipShot"
cp Info.plist "$APP/Contents/Info.plist"
# 圖示只需要產生一次；要重做就刪掉 AppIcon.icns
if [ ! -f AppIcon.icns ]; then
  swift icon.swift build/AppIcon.iconset
  iconutil -c icns build/AppIcon.iconset -o AppIcon.icns
fi
cp AppIcon.icns "$APP/Contents/Resources/"
codesign --force --sign - "$APP"
codesign --verify --strict "$APP" && echo "完成：$APP"
