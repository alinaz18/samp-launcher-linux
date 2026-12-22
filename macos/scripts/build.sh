#!/usr/bin/env bash
# Сборка universal «SA-MP Launcher.app» (Apple Silicon + Intel). Нужен Xcode.
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release --arch arm64 --arch x86_64
BIN=$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)
APP="dist/SA-MP Launcher.app"
rm -rf dist
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/SAMPLauncher" "$APP/Contents/MacOS/"
cp Info.plist "$APP/Contents/"
swift scripts/icon.swift ../data/samp-launcher.svg dist/icon.iconset
iconutil -c icns dist/icon.iconset -o "$APP/Contents/Resources/icon.icns"
codesign --force --sign - "$APP"
echo "Готово / Done: macos/$APP"
