#!/bin/zsh
# Package a fresh universal app without touching an installed or running copy.
set -euo pipefail
cd "${0:A:h}/.."
build="$(plutil -extract CFBundleVersion raw Info.plist)"
out="$PWD/.build/PromptCast-build-$build.dmg"
mkdir -p .build
if [[ -e "$out" || -L "$out" ]]; then
    echo "Move the previous image before packaging again: $out" >&2
    exit 1
fi
work="$(mktemp -d "$PWD/.build/package.XXXXXXXX")"
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/Tools" "$work/volume"
cp -X Info.plist build.sh "$work/"
cp -X Tools/Icon.swift "$work/Tools/"
mkdir "$work/Sources"
cp -X Sources/*.swift "$work/Sources/"
cd "$work"

# Use build.sh for the native slice, icon and metadata. Build the other
# architecture with the same SDK and deployment target before signing.
other=x86_64
if [[ "$(uname -m)" == x86_64 ]]; then other=arm64; fi
swiftc -I "$(xcrun --sdk macosx --show-sdk-path)/usr/include/libxml2" -swift-version 5 \
    -target "$other-apple-macosx14.0" -O Sources/*.swift -o other-slice &
compiler=$!
./build.sh
wait "$compiler"
app="volume/PromptCast.app"
mv .build/PromptCast.app "$app"
binary="$app/Contents/MacOS/PromptCast"
lipo -create "$binary" other-slice -output universal
mv universal "$binary"
lipo "$binary" -verify_arch arm64 x86_64
codesign --force --sign "${PROMPTCAST_SIGN_IDENTITY:--}" "$app"
codesign --verify --strict --deep --all-architectures "$app"

ln -s /Applications volume/Applications
hdiutil create -quiet -fs HFS+ -format UDZO -volname "PromptCast" -srcfolder volume image.dmg
hdiutil verify -quiet image.dmg
mv -n image.dmg "$out"
shasum -a 256 "$out"
