#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

CONFIG="${1:-release}"
swift build -c "$CONFIG"

BIN="$ROOT/.build/$CONFIG/GridDraw"
APP="$ROOT/build/GridDraw.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cp "$BIN" "$APP/Contents/MacOS/GridDraw"
cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
VERSION="$(plutil -extract CFBundleShortVersionString raw -o - "$APP/Contents/Info.plist")"
BUILD_NUMBER="$(plutil -extract CFBundleVersion raw -o - "$APP/Contents/Info.plist")"
printf 'APPL????' > "$APP/Contents/PkgInfo"

ICON_PNG="$ROOT/Resources/AppIcon.png"
ICONSET="$ROOT/build/AppIcon.iconset"
rm -rf "$ICONSET"
# Render each icon size from the monochrome generator so 16px and 32px stay sharp.
swift "$ROOT/Scripts/generate-icon.swift" "$ICON_PNG" "$ICONSET"
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns"
rm -rf "$ICONSET"

codesign --force --deep --sign - --timestamp=none "$APP"
codesign --verify --verbose=2 "$APP"
echo "Built GridDraw v$VERSION (Build $BUILD_NUMBER) at $APP"
