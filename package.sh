#!/bin/bash
# 編譯並打包成 build/Pastemunk-<版本>.zip
set -euo pipefail
cd "$(dirname "$0")"
./build.sh
VERSION=$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' Info.plist)
DIR="build/Pastemunk-$VERSION"
rm -rf "$DIR" "$DIR.zip" && mkdir -p "$DIR"
ditto build/Pastemunk.app "$DIR/Pastemunk.app"
cp docs/first-launch.txt "$DIR/首次開啟說明.txt"
ditto -c -k --keepParent --norsrc --noextattr "$DIR" "$DIR.zip"
(cd build && shasum -a 256 "Pastemunk-$VERSION.zip" | tee "Pastemunk-$VERSION.zip.sha256")
