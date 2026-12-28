#!/bin/zsh -f
# First install only. Run this from an inspected source release on an approved Mac.
set -eu
set -o pipefail
cd "${0:A:h}"
stop() { print -u2 -r -- "PromptCast stopped. $1"; exit 1; }
usage() { print 'Use ./install.sh --check to check this Mac, or ./install.sh --install to build and install a new copy in ~/Applications.'; }
case "${1:---help}" in
  --check|--install) (( $# == 1 )) || { usage; exit 2; } ;;
  -h|--help) usage; exit 0 ;;
  *) usage; exit 2 ;;
esac
[[ "$(uname -s)" == Darwin ]] || stop "Use a Mac running macOS 14 or newer."
(( EUID != 0 )) || stop "Run as your regular Mac user without sudo."
version=$(sw_vers -productVersion) || stop "Could not identify your macOS version."
[[ "${version%%.*}" == <14-> ]] || stop "This Mac needs macOS 14 or newer."
[[ "$HOME" == /* && -d "$HOME" && -w "$HOME" ]] || stop "Your home folder must be writable."
apps="$HOME/Applications"
dest="$apps/PromptCast.app"
[[ ! -L "$apps" && ( ! -e "$apps" || ( -d "$apps" && -w "$apps" ) ) ]] ||
    stop "Your Applications folder must be a writable local folder. Check with IT."
check_destination() {
    if pgrep -x PromptCast >/dev/null; then
        stop "PromptCast is running. Keep your draft open or save it before quitting. No app was replaced."
    else
        [[ $? == 1 ]] || stop "Could not check for a running copy. Ask IT for help."
    fi
    for existing in "$dest" /Applications/PromptCast.app /opt/homebrew/opt/promptcast/PromptCast.app /usr/local/opt/promptcast/PromptCast.app; do
        if [[ -e "$existing" || -L "$existing" ]]; then
            stop "An installation or another item named PromptCast already exists. Use your existing copy or its original update method. Nothing was replaced."
        fi
    done
    if command -v promptcast >/dev/null; then
        stop "A promptcast command already exists. Check your original install method before adding another copy."
    fi
}
check_destination
tools="Apple developer tools are missing or out of date. Ask IT for Xcode Command Line Tools with Swift 5.9 or newer."
xcode-select -p >/dev/null 2>&1 || stop "$tools"
sdk=$(xcrun --sdk macosx --show-sdk-path 2>/dev/null) || stop "$tools"
[[ -f "$sdk/usr/include/libxml2/libxml/parser.h" ]] || stop "$tools"
compiler=$(xcrun --find swiftc 2>/dev/null) || stop "$tools"
swiftVersion=$("$compiler" --version 2>/dev/null) || stop "$tools"
[[ "$swiftVersion" =~ 'Swift version ([0-9]+)\.([0-9]+)' ]] || stop "$tools"
(( match[1] > 5 || (match[1] == 5 && match[2] >= 9) )) || stop "$tools"
[[ -f Info.plist && -f build.sh && -f Sources/main.swift && -f Tools/Icon.swift ]] ||
    stop "The source folder is incomplete. Get a fresh PromptCast release ZIP."
build=$(plutil -extract CFBundleVersion raw Info.plist) || stop "Could not verify the build number."
print "Ready to build PromptCast $build on macOS $version. Company approval is still required where applicable."
if [[ "$1" == --check ]]; then
    print 'No app was installed. Run ./install.sh --install when ready.'
    exit 0
fi

# Stage just the product sources on the destination volume. Ignore stale .build
# directories, test apps and user signing preferences.
mkdir -p "$apps" || stop "Could not create your Applications folder. Check with IT."
stage=$(mktemp -d "$apps/.PromptCast.XXXXXXXX") || stop "Could not create a temporary build folder. Check available space and access."
trap 'rm -rf -- "$stage"' EXIT
trap 'exit 1' INT TERM HUP
mkdir "$stage/Tools" "$stage/Sources"
cp -X Info.plist build.sh "$stage/"
cp -X Tools/Icon.swift "$stage/Tools/"
cp -X Sources/*.swift "$stage/Sources/"
print "Building locally. This may take a few minutes…"
unset PROMPTCAST_SIGN_IDENTITY
/bin/zsh -f "$stage/build.sh" || stop "Build failed. Check free space and Apple developer tools. On a managed Mac, ask IT to review the error."
bundle="$stage/.build/PromptCast.app"
plist="$bundle/Contents/Info.plist"
[[ -x "$bundle/Contents/MacOS/PromptCast" &&
   "$(plutil -extract CFBundleIdentifier raw "$plist")" == local.draftkey.mac &&
   "$(plutil -extract CFBundleVersion raw "$plist")" == "$build" ]] ||
    stop "The app identity or build number did not match the source."
codesign --verify --deep --strict "$bundle" || stop "The local signature check failed. No app was installed."
check_destination
# RENAME_EXCL fails even if a second installer created the destination mid-build.
xcrun swift -e 'import Darwin; exit(renamex_np(CommandLine.arguments[1], CommandLine.arguments[2], UInt32(RENAME_EXCL)) == 0 ? 0 : 1)' "$bundle" "$dest" ||
    stop "Cannot place the app in ~/Applications. Check for another copy or ask IT."
print 'Installed in ~/Applications/PromptCast.app. Open that copy, then choose Run demo. A managed Mac may require IT approval.'
