#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")/.."
root="$PWD"
output="$root/dist/Notah.app"
mkdir -p "$root/.build/module-cache" "$root/dist"
export CLANG_MODULE_CACHE_PATH="$root/.build/module-cache"
export SWIFTPM_MODULECACHE_OVERRIDE="$CLANG_MODULE_CACHE_PATH"

staging="$(mktemp -d "$root/.build/notah-package.XXXXXXXX")"
trap 'rm -rf "$staging"' EXIT
app="$staging/Notah.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$root/Scripts/Info.plist" "$app/Contents/Info.plist"

sdk="$(xcrun --sdk macosx --show-sdk-path)"
binaries=()
for arch in arm64 x86_64; do
    triple="$arch-apple-macosx13.0"
    binary="$staging/Notah-$arch"
    swiftc -O -whole-module-optimization -parse-as-library -module-name Notah -Xfrontend -disable-sandbox \
        -sdk "$sdk" -target "$triple" -module-cache-path "$CLANG_MODULE_CACHE_PATH" \
        "$root"/Sources/Notah/*.swift -o "$binary"
    binaries+=("$binary")
done
lipo -create "${binaries[@]}" -output "$app/Contents/MacOS/Notah"
chmod +x "$app/Contents/MacOS/Notah"

iconset="$staging/Notah.iconset"
mkdir "$iconset"
swift -module-cache-path "$CLANG_MODULE_CACHE_PATH" "$root/Scripts/MakeIcon.swift" "$staging/Icon.png"
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" "$staging/Icon.png" --out "$iconset/icon_${size}x${size}.png" >/dev/null
    twice="$((size * 2))"
    sips -z "$twice" "$twice" "$staging/Icon.png" --out "$iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$iconset" -o "$app/Contents/Resources/Notah.icns"

codesign --force --sign - --timestamp=none "$app"
codesign --verify --strict "$app"
if [[ -e "$output" ]]; then
    mv "$output" "$staging/Previous-Notah.app"
fi
if ! mv "$app" "$output"; then
    if [[ -e "$staging/Previous-Notah.app" ]]; then
        mv "$staging/Previous-Notah.app" "$output"
    fi
    exit 1
fi
printf 'Built %s\n' "$output"
