#!/bin/bash
# 編譯出 build/Pastemunk.app（Apple 晶片與 Intel 通用）
set -euo pipefail
cd "$(dirname "$0")"
APP=build/Pastemunk.app
rm -rf "$APP" && mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

compile() { swiftc -O -target "$1-apple-macos13.0" Sources/*.swift -o "build/Pastemunk-$1"; }
compile arm64 & ARM=$!
compile x86_64 & INTEL=$!
wait $ARM
wait $INTEL
lipo -create build/Pastemunk-arm64 build/Pastemunk-x86_64 -output "$APP/Contents/MacOS/Pastemunk"

cp Info.plist "$APP/Contents/Info.plist"
# 圖示只需要產生一次；要重做就刪掉 AppIcon.icns
if [ ! -f AppIcon.icns ]; then
  swift icon.swift build/AppIcon.iconset
  iconutil -c icns build/AppIcon.iconset -o AppIcon.icns
fi
cp AppIcon.icns "$APP/Contents/Resources/"
codesign --force --sign - "$APP"
codesign --verify --strict "$APP" && echo "完成：$APP"
