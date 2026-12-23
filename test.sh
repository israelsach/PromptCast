#!/bin/zsh
set -euo pipefail
cd "${0:A:h}"
mkdir -p .build
swiftc -I "$(xcrun --sdk macosx --show-sdk-path)/usr/include/libxml2" -swift-version 5 Sources/Links.swift Sources/Provider.swift Sources/Transform.swift Sources/Slack.swift Sources/Context.swift Sources/FolderReader.swift Sources/Selection.swift Sources/Placement.swift Sources/Replacement.swift Tests/SelectionTest.swift -o .build/test-selection
.build/test-selection
swiftc -swift-version 5 Sources/Provider.swift Sources/Transform.swift Sources/Slack.swift Sources/Context.swift Sources/FolderReader.swift Sources/ActionSearch.swift Tests/Test.swift -o .build/test
.build/test "$@"
swiftc -swift-version 5 Sources/Provider.swift Sources/Transform.swift Sources/Slack.swift Sources/Context.swift Sources/FolderReader.swift Sources/Shortcut.swift Tests/ShortcutTest.swift -o .build/test-shortcut
.build/test-shortcut
swiftc -swift-version 5 -target "$(uname -m)-apple-macosx14.0" Sources/Provider.swift Sources/Transform.swift Sources/Slack.swift Sources/Context.swift Sources/FolderReader.swift Sources/Screenshot.swift Tests/ScreenshotTest.swift -o .build/test-screenshot
.build/test-screenshot "$@"
swiftc -swift-version 5 Sources/Provider.swift Sources/Transform.swift Sources/Slack.swift Sources/Context.swift Sources/FolderReader.swift Tests/ContextTest.swift -o .build/test-context
.build/test-context "$@"
swiftc -swift-version 5 Sources/Provider.swift Sources/Transform.swift Sources/Slack.swift Sources/Context.swift Sources/FolderReader.swift Tests/ProfileTest.swift -o .build/test-profile
.build/test-profile "$@"
