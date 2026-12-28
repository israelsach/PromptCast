#!/bin/zsh -f
set -euo pipefail
cd "${0:A:h}/.."
tmp=$(mktemp -d "${TMPDIR:-/tmp}/PromptCastTest.XXXXXXXX")
trap 'rm -rf -- "$tmp"' EXIT
export HOME="$tmp/Test Mac"
mkdir -p "$HOME" "$tmp/bin" "$tmp/src/Sources" "$tmp/src/Tools"
export PATH="$tmp/bin:/usr/bin:/bin:/usr/sbin:/sbin"
cp Info.plist install.sh "$tmp/src/"
touch "$tmp/src/Sources/main.swift" "$tmp/src/Tools/Icon.swift"
print '#!/bin/zsh\nexit ${PC_RUNNING:-1}' > "$tmp/bin/pgrep"
print '#!/bin/zsh\nprint ${PC_OS:-14.1}' > "$tmp/bin/sw_vers"
# Isolate machine-wide installations from the synthetic HOME.
sed -i '' 's| /Applications/PromptCast.app /opt/homebrew/opt/promptcast/PromptCast.app /usr/local/opt/promptcast/PromptCast.app| "$HOME/System/PromptCast.app"|' "$tmp/src/install.sh"
chmod +x "$tmp/bin/"*
print 'exit 1' > "$tmp/src/build.sh"
dest="$HOME/Applications/PromptCast.app"
installer="$tmp/src/install.sh"
reject() {
    if "$installer" --install >"$tmp/log" 2>&1 || ! grep -Fq "$1" "$tmp/log"; then
        cat "$tmp/log"; exit 1
    fi
}
PC_RUNNING=0 reject 'is running'
PC_OS=13.2 reject 'macOS 14'
mkdir -p "$dest"
print untouched > "$dest/marker"
reject 'already exists'
[[ "$(cat "$dest/marker")" == untouched ]]
mv "$dest" "$HOME/existing"
ln -s "$HOME/absent" "$dest"
reject 'already exists'
unlink "$dest"
print '#!/bin/zsh\nexit 1' > "$tmp/bin/xcode-select"
chmod +x "$tmp/bin/xcode-select"
reject 'developer tools'
unlink "$tmp/bin/xcode-select"
"$installer" --check
[[ ! -e "$dest" ]]
reject 'Build failed'
[[ ! -e "$dest" ]]
print 'cd "${0:A:h}"; mkdir -p .build/PromptCast.app/Contents/MacOS; cp Info.plist .build/PromptCast.app/Contents/; cp /usr/bin/true .build/PromptCast.app/Contents/MacOS/PromptCast' > "$tmp/src/build.sh"
reject 'signature check failed'
[[ ! -e "$dest" && -z "$(ls -A "$HOME/Applications")" ]]
print 'PASS • managed Mac installer preflight, running app, OS, existing copy, symlink, missing tools, failed build, signature failure and cleanup.'
if [[ "${1:-}" == --build ]]; then
    cp -X Sources/*.swift "$tmp/src/Sources/"
    cp -X Tools/Icon.swift "$tmp/src/Tools/"
    cp -X build.sh "$tmp/src/"
    "$installer" --install
    codesign --verify --strict --deep "$dest"
    [[ "$(plutil -extract CFBundleVersion raw "$dest/Contents/Info.plist")" == "$(plutil -extract CFBundleVersion raw Info.plist)" ]]
    reject 'already exists'
    print 'PASS • installed a signed build in a disposable home, verified version and refused a second installation.'
fi
