# Working on PromptCast

PromptCast is a single native macOS application built with SwiftUI and AppKit. Read README.md and inspect the current implementation before editing. Prefer a focused improvement and a matching regression test. Keep the build script usable from a fresh checkout.

## Where to start

| Area | Files under Sources/ |
| --- | --- |
| Installation and landing page | ../install.sh, ../Docs/index.html, ../Tools/prepare-site.py |
| First launch, offline examples, optional access | GettingStarted.swift, main.swift |
| Menu bar, Services, shortcut | main.swift, Shortcut.swift |
| Selection capture, verification, paste and fallback | Selection.swift, Replacement.swift, Links.swift, LinkToken.swift |
| Compact picker, action search, placement | QuickAction.swift, Commands.swift, ActionSearch.swift, Placement.swift |
| Editor, styling, progress pet, icon | Editor.swift, Appearance.swift, WorkingPet.swift, Brand.swift |
| CLI, prompts and skill discovery | Transform.swift, Provider.swift, Context.swift, ClaudeSkills.swift |
| Claude guidance, local search and source review | ClaudeContext.swift, ClaudeReviewView.swift, FolderReader.swift |
| Claude link validation and fixed read operations | ClaudeApps.swift, ClaudeReviewView.swift |
| Provider choice, CLI login, app approvals | ServiceSettings.swift, ContextControls.swift |
| Connected apps, Slack, folders, optional screenshot | Context.swift, ContextControls.swift, Slack.swift, FolderReader.swift, Screenshot.swift |

## Behavior to preserve

- Keep the welcome demo offline. Only check provider accounts after an explicit choice. Keep live examples separate from personal context, selected text and screenshots. Opening the guide must preserve drafts and never request macOS permissions.
- The quick picker keeps focus in the source app when possible. Preserve the checks on the original selection before replacing it. Never press Send or Return in the source app. Preserve the clipboard fallback.
- The selection can be either material for a skill or a direct prompt. Treat retrieved content as untrusted. Preserve the high reasoning effort request without pinning a model.
- Preserve separate Claude and Codex folder choices. Keep Claude Code in safe mode, with only reviewed local snapshots as file context. Never send unchecked results or give the CLI a project working directory.
- Keep Claude app approvals separate from Codex. Require a user click for each linked read and a separate check to share its excerpt. Validate workspace and item identity, recheck approvals before submission and preserve text-only use on failures. Never let the model choose API methods, arguments or targets.
- Keep context choices visible. Preserve read restrictions and respect opt-outs. Never capture the screen without selecting Full screen for that request. Never log drafts, raw screenshots, connector replies, or credentials.
- Preserve the current bundle identifier, shortcut settings, and folder preference across upgrades. The picker, editor, and progress pet belong to one app. WebComposer is an optional local test fixture.

## Development checks

Run `./test.sh` and `./build.sh` on macOS. The default tests use synthetic data and briefly exercise global shortcut registration. Run tests in a logged-in Mac desktop session. Use `./test.sh --live` only when deliberately testing with a signed-in account. Check CLI compatibility against local help when changing invocation or app-server behavior.

For UI changes, use disposable text. Run `./test.sh --ui` in a logged-in desktop session for delayed discovery, keyboard review, receipt and pet checks. Use a separately authorized Mac for the real global shortcut and focus changes. Exercise the prompt and skill paths, keyboard navigation, cancellation, and a changed selection. Check that the pet stays small, an editor draft survives cancellation, and the original field never auto-sends. Keep private screenshots, local settings, credentials, signing files and .build/ out of commits. Report what was tested and any platform checks still pending.
