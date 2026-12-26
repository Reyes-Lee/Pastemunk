#!/bin/bash
# 執行測試。使用獨立的剪貼簿和暫存資料夾，不會動到你的剪貼簿、截圖或設定。
# 介面預覽圖會存到 build/previews/<架構>/
# 在 Apple 晶片上測 Intel 版（需要 Rosetta）：ARCH=x86_64 ./test.sh
set -euo pipefail
cd "$(dirname "$0")"
ARCH=${ARCH:-$(uname -m)}
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
mkdir -p "build/previews/$ARCH"
swiftc -target "$ARCH-apple-macos13.0" $(ls Sources/*.swift | grep -v main.swift) Tests/main.swift -o "build/tests-$ARCH"
"build/tests-$ARCH" "$TMP"
cp "$TMP"/*.png "build/previews/$ARCH/"
