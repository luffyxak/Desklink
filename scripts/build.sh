#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
root="$PWD"
work="$root/.build"
app="$root/build/DeskLink.app"
mkdir -p "$work" "$app/Contents/MacOS" "$app/Contents/Resources" "$work/DeskLink.iconset"
swift scripts/icon.swift "$work/icon.png"
sips -s format png -z 192 192 "$work/icon.png" --out Bridge/web/icon.png >/dev/null
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" "$work/icon.png" --out "$work/DeskLink.iconset/icon_${size}x${size}.png" >/dev/null
    double=$((size*2))
    sips -z "$double" "$double" "$work/icon.png" --out "$work/DeskLink.iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$work/DeskLink.iconset" -o "$app/Contents/Resources/DeskLink.icns"
export MACOSX_DEPLOYMENT_TARGET=14.0
export CGO_ENABLED=1
go build -trimpath -buildmode=c-archive -o "$work/libDesk.a" ./Bridge
swiftc -swift-version 5 -O -parse-as-library -target "$(uname -m)-apple-macosx14.0" \
    -I "$work" -import-objc-header Mac/Bridge.h Mac/*.swift Shared/*.swift "$work/libDesk.a" \
    -framework Security -framework CoreFoundation -framework SystemConfiguration \
    -o "$app/Contents/MacOS/DeskLink"
cp Mac/Info.plist "$app/Contents/Info.plist"
codesign --force --sign - --identifier local.desklink.host "$app"
codesign --verify --strict "$app"
echo "$app"
