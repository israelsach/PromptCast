#!/bin/zsh
# Install only for the current user. Preserve existing skills in either search root.
set -euo pipefail
cd "${0:A:h}/.."
for root in "$HOME/.agents/skills" "$HOME/.codex/skills"; do
    if [[ -e "$root/text-refinement" || -L "$root/text-refinement" ]]; then
        echo "Existing text-refinement path found in $root. Left it unchanged."
        exit 0
    fi
done
dest="$HOME/.agents/skills/text-refinement"
mkdir -p "${dest:h}"
mkdir "$dest"
cp -n Examples/text-refinement/SKILL.md "$dest/SKILL.md"
echo "Installed the Text Refinement example. Reopen the PromptCast picker to see it."
