#!/bin/zsh
set -euo pipefail
cd "${0:A:h}"
bundle="$PWD/.build/PromptCast.app"
icons="$PWD/.build/PromptCast.iconset"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources" "$icons"
swiftc -swift-version 5 -target "$(uname -m)-apple-macosx14.0" Sources/Brand.swift Tools/Icon.swift -o .build/MakeIcon
.build/MakeIcon "$icons"
iconutil -c icns "$icons" -o "$bundle/Contents/Resources/PromptCast.icns"
plutil -lint Info.plist
cp Info.plist "$bundle/Contents/"
swiftc -I "$(xcrun --sdk macosx --show-sdk-path)/usr/include/libxml2" -swift-version 5 -target "$(uname -m)-apple-macosx14.0" -O Sources/*.swift -o "$bundle/Contents/MacOS/PromptCast"
# Leave certificate selection to the builder. Never choose a Keychain identity implicitly.
codesign --force --sign "${PROMPTCAST_SIGN_IDENTITY:--}" "$bundle"
codesign --verify --strict "$bundle"
if [[ "${1:-}" == "--install" ]]; then
    mkdir -p "$HOME/Applications"
    if [[ -e "$HOME/Applications/PromptCast.app" ]] && [[ "$(plutil -extract CFBundleIdentifier raw "$HOME/Applications/PromptCast.app/Contents/Info.plist")" != "local.draftkey.mac" ]]; then
        echo "Another app already uses the name PromptCast." >&2
        exit 1
    fi
    ditto "$bundle" "$HOME/Applications/PromptCast.app"
    codesign --verify --strict "$HOME/Applications/PromptCast.app"
fi
