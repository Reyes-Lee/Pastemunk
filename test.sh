#!/bin/bash
# 執行測試。使用獨立的剪貼簿和暫存資料夾，不會動到你的剪貼簿、截圖或設定。
# 介面預覽圖會存到 build/previews/
set -euo pipefail
cd "$(dirname "$0")"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
mkdir -p build/previews
swiftc -target "$(uname -m)-apple-macos13.0" $(ls Sources/*.swift | grep -v main.swift) Tests/main.swift -o build/tests
build/tests "$TMP"
cp "$TMP"/*.png build/previews/
