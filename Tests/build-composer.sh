#!/bin/zsh
set -euo pipefail
cd "${0:A:h}/.."
folder=.build/WebComposer.app/Contents
mkdir -p "$folder/MacOS" "$folder/Resources"
cp Tests/Composer.html "$folder/Resources"
plutil -create xml1 "$folder/Info.plist"
plutil -insert CFBundleExecutable -string WebComposer "$folder/Info.plist"
plutil -insert CFBundleIdentifier -string local.promptcast.fixture "$folder/Info.plist"
plutil -insert CFBundlePackageType -string APPL "$folder/Info.plist"
swiftc -target "$(uname -m)-apple-macosx14.0" Tests/WebComposer.swift -o "$folder/MacOS/WebComposer"
codesign --force --sign - .build/WebComposer.app
