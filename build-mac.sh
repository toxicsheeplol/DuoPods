#!/bin/zsh
set -eu
cd "$(dirname "$0")"
build="${1:-$PWD/build}"
mkdir -p "$build"
build="$(cd "$build" && pwd)"
app="$build/DuoPods.app/Contents"
mkdir -p "$app/MacOS" "$app/Resources" "$build/cache"
cp macOS/Info.plist "$app/"
swiftc -module-cache-path "$build/cache" Icons.swift -o "$build/icons"
artwork="$PWD/Artwork/AirPodsPro.png"
(cd "$build" && ./icons "$artwork")
cp "$build/DuoPods.icns" "$build/Earbuds.png" "$PWD/Artwork/OpenCase.png" "$PWD/Artwork/CaseMotion.png" "$PWD/Artwork/CaseClose.png" "$app/Resources/"
for arch in arm64 x86_64; do
    swiftc -module-cache-path "$build/cache" -O -whole-module-optimization -target "$arch-apple-macos13.0" macOS/*.swift -o "$build/$arch"
done
lipo -create "$build/arm64" "$build/x86_64" -output "$app/MacOS/DuoPods"
codesign --force --sign - "$build/DuoPods.app"
codesign --verify --deep --strict "$build/DuoPods.app"
