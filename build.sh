#!/bin/bash
# Test, then build "build/Clipshelf.app".
set -euo pipefail
cd "$(dirname "$0")"
rm -rf build
app="build/Clipshelf.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"

swiftc -o build/tests Sources/Store.swift Tests/main.swift
build/tests

for arch in arm64 x86_64; do
    swiftc -O -target "$arch-apple-macos14.0" -o "build/bin-$arch" Sources/*.swift
done
lipo -create build/bin-arm64 build/bin-x86_64 -output "$app/Contents/MacOS/Clipshelf"

swift icon.swift build/AppIcon.iconset
iconutil -c icns build/AppIcon.iconset -o "$app/Contents/Resources/AppIcon.icns"
cp Info.plist "$app/Contents/Info.plist"
codesign --force --sign - "$app"
echo "built $app"
