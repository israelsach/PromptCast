#!/bin/zsh
set -euo pipefail
cd "${0:A:h}"
mkdir -p .build
core=(Sources/LinkToken.swift Sources/ClaudeApps.swift Sources/Provider.swift Sources/ClaudeSkills.swift Sources/ClaudeContext.swift Sources/Transform.swift Sources/Slack.swift Sources/Context.swift Sources/FolderReader.swift)
swiftc -I "$(xcrun --sdk macosx --show-sdk-path)/usr/include/libxml2" -swift-version 5 Sources/Links.swift "${core[@]}" Sources/Selection.swift Sources/Placement.swift Sources/Replacement.swift Tests/SelectionTest.swift -o .build/test-selection
.build/test-selection
swiftc -swift-version 5 "${core[@]}" Sources/ActionSearch.swift Tests/Test.swift -o .build/test
.build/test "$@"
swiftc -swift-version 5 "${core[@]}" Sources/Shortcut.swift Tests/ShortcutTest.swift -o .build/test-shortcut
.build/test-shortcut
swiftc -swift-version 5 -target "$(uname -m)-apple-macosx14.0" "${core[@]}" Sources/Screenshot.swift Tests/ScreenshotTest.swift -o .build/test-screenshot
.build/test-screenshot "$@"
swiftc -swift-version 5 "${core[@]}" Tests/ContextTest.swift -o .build/test-context
.build/test-context "$@"
swiftc -swift-version 5 "${core[@]}" Tests/ProfileTest.swift -o .build/test-profile
.build/test-profile "$@"
swiftc -swift-version 5 "${core[@]}" Sources/ActionSearch.swift Tests/ClaudeSkillsTest.swift -o .build/test-claude-skills
.build/test-claude-skills
swiftc -swift-version 5 "${core[@]}" Tests/ClaudeContextTest.swift -o .build/test-claude-context
.build/test-claude-context
swiftc -swift-version 5 "${core[@]}" Tests/ClaudeAppsTest.swift -o .build/test-claude-apps
.build/test-claude-apps

# Optional foreground UI tests. The synthetic driver replaces the live request entry point.
if [[ "${1:-}" == "--ui" ]]; then
    ui=(Sources/*.swift)
    ui=("${(@)ui:#Sources/main.swift}")
    swiftc -I "$(xcrun --sdk macosx --show-sdk-path)/usr/include/libxml2" -swift-version 5 -target "$(uname -m)-apple-macosx14.0" "${(@)ui:#Sources/Screenshot.swift}" Tests/PickerTest.swift -o .build/test-picker
    .build/test-picker -PromptCastProvider Codex -PromptCastUseApps NO -DraftKeyContextFolder ""
    .build/test-picker -PromptCastProvider Claude -PromptCastClaudeGuidance NO -PromptCastClaudeUseApps NO -PromptCastClaudeFolder ""
fi
