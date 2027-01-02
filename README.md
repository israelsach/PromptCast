# PromptCast

**Ask Claude or Codex without leaving the app you’re typing in.** Select a question in a Slack draft, a note, or another editable field on your Mac. PromptCast replaces it with the answer. You can edit the result before you send it.

[**Try the interactive demo**](https://israelsach.github.io/PromptCast/) · [Install with Codex or Claude Code](https://israelsach.github.io/PromptCast/#install) · [Download for Mac](#download-the-dmg) · [Work Mac setup](https://israelsach.github.io/PromptCast/#work)

https://github.com/user-attachments/assets/10f72901-a754-40bc-ab7a-379868dded21

[Watch the 48-second walkthrough with English captions](https://israelsach.github.io/PromptCast/#how) · [Download the 1080p video](https://github.com/israelsach/PromptCast/raw/refs/heads/main/Docs/Demo/PromptCast-Walkthrough.mp4) · [English captions](Docs/Demo/PromptCast.en.vtt)

## Try it where you work

You’re writing a weekly update in Slack. You have the numbers, but you need the percentage change.

1. Type and select “We had 240 signups last week and 312 this week. How much did signups grow? Write a short update for the team.”
2. Press **⌃⌥Space** (Control–Option–Space) if you’ve enabled the global shortcut. You can also right-click and choose **Services → Rewrite with PromptCast** in supported apps.
3. Choose **Ask Claude** or **Ask Codex**, press **Return**, and review any requested context. Your draft might now read “Weekly signups grew by 30%, from 240 to 312.”

For repeat tasks, choose one of [your own skills](#your-skills) in the same picker. The walkthrough shows a **Split the Bill** skill in WhatsApp. If PromptCast can’t safely replace a selection made with the shortcut, it copies the answer so you can paste it yourself.

## Quick start

Choose one installation method. PromptCast requires macOS 14 or later. For live answers, sign in to the Codex CLI or Claude Code. Save your drafts and quit any running copy before switching versions.

### Install with Codex or Claude Code

The [PromptCast installation page](https://israelsach.github.io/PromptCast/#install) offers **Copy prompt** for each assistant. Paste it into a new local session on your Mac. The prompt tells your assistant to verify the named ZIP against a pinned SHA-256 before extraction, review the source, check this Mac, build in a temporary folder and verify the installed app. The offline demo needs no provider account. No sign-in or permission grant is part of installation.

**On a work Mac** check that your organization approves the app, your AI assistant and local builds. If blocked, stop and share this repository and the [release checksums](https://github.com/israelsach/PromptCast/releases) with IT. Keep macOS protections enabled. A local build still needs your organization’s approval.

### First installation from source

From an inspected release ZIP, open Terminal in the enclosed PromptCast folder. You need macOS 14 or newer and compatible Apple Command Line Tools. The first command only checks prerequisites. The installer checks again and stops for a running copy, an existing installation in a standard location, missing tools or a failed build.

```sh
./install.sh --check
./install.sh --install
open "$HOME/Applications/PromptCast.app"
```

The script builds only the app, uses an ad hoc signature and never requests admin access. For upgrades, use your original installation method after saving any open drafts.

### Homebrew

Install [Homebrew](https://brew.sh/) and the Apple Command Line Tools for your macOS version. Run these commands in Terminal to build PromptCast on your Mac and open it.

```sh
brew install israelsach/promptcast/promptcast
promptcast
```

The [PromptCast tap](https://github.com/israelsach/homebrew-promptcast) verifies the release ZIP against a pinned SHA-256 checksum. Homebrew keeps the app in its own directory and leaves existing copies in Applications untouched. Use `promptcast` to launch the Homebrew copy, or `open -R "$(brew --prefix promptcast)/PromptCast.app"` to reveal it in Finder.

Quit PromptCast before updating. Run `brew update && brew upgrade promptcast`, then run `promptcast` again. To remove the Homebrew copy, run `brew uninstall promptcast` and `brew untap israelsach/promptcast`.

If Homebrew reports outdated Command Line Tools, check Software Update or ask your Mac administrator. Local builds use an ad hoc signature. Your organization’s security and selection access policies still apply.

### Download the DMG

[**Latest published download**](https://github.com/israelsach/PromptCast/releases/latest) · Select the PromptCast DMG for Apple silicon and Intel · macOS 14 or later

1. Open the disk image and drag **PromptCast** to **Applications**. If you already use `~/Applications`, drag it there instead to keep one copy.
2. Eject the disk image and open the installed app.

This beta is ad hoc signed and has no Apple notarization. macOS may block the first launch. Check the [release checksums](https://github.com/israelsach/PromptCast/releases/latest) and follow [Apple’s guidance for downloaded apps](https://support.apple.com/en-us/102445) and your organization’s policies.

### Developer build or manual upgrade

For a local build, install Apple Command Line Tools with Swift using `xcode-select --install` if needed. Save open drafts, quit PromptCast and run these commands from the project root in a logged-in desktop session.

```sh
./test.sh
./build.sh --install
open "$HOME/Applications/PromptCast.app"
```

### First run

Build 26 and newer include an offline walkthrough. Build 25 opens directly in the editor. If you already configured PromptCast or have selection access, open the cat menu and choose **Getting Started…** to try the walkthrough.

1. Choose **Brainstorm** or **Calculate** and press **Run demo**. The typing cat appears and a built-in answer replaces the highlighted example. No account, clipboard, other app, Accessibility or Screen Recording access is needed. Press Esc to stop or **Reset** to try again.
2. For a live example, choose **Use my AI…**. PromptCast checks local CLI sign-in status. Choose a signed-in provider, then press **Ask Codex** or **Ask Claude** to submit the displayed example. Your provider’s normal usage applies. PromptCast adds its standard instructions and skips personal guidance, skills, folders, app reads and screenshots for this example.
3. Choose **Open editor** to write your own prompt. Check the provider and context controls before submitting. You can skip the walkthrough at any time. Return to an existing editor to resume its draft.

For the quickest in-place test, type “What is 16 plus 7? Return just the number.” in TextEdit. Select the question, right-click and choose **Services → Rewrite with PromptCast**. Choose Ask and press Return. Services works in supported apps without Accessibility. To assign keys to the Service, follow [Apple’s Services guide](https://support.apple.com/guide/mac-help/use-services-in-apps-mchlp1012/mac). Choose a different combination from the global shortcut.

**Sign-in** — Click the provider name in the editor or choose **AI Service & Apps…** from the cat menu. Use **Sign in…** to start the official CLI login in Terminal. Finish it there, then click **Refresh**. Choose a signed-in service. PromptCast stores the service choice locally and never asks for your password or copies credentials.

**Optional global shortcut** — Open **Shortcut Setup…** from the cat menu. In build 25, this item was called **Enable Selection Access…**. The info icon in the editor shows the running build, identifier, location, registration, last shortcut and menu attempts, and latest request receipt. This diagnostic panel keeps only session metadata.

### Your skills

The default installation leaves your skills untouched. Codex lists enabled personal, project and plugin skills through its CLI. Claude mode lists local writing skills from `~/.claude/skills` (or the configured Claude directory), `~/.agents/skills` and supported user plugins. The source labels **Claude**, **Agents** and **plugin@marketplace** distinguish skills with the same name. Hover over a skill in the picker to see its file path. PromptCast reads the selected skill’s own `SKILL.md` when you run it. The app does not bundle the repository example or use it as a fallback.

### Privacy in the editor and picker

The chosen provider receives the selection, the full instructions of any selected skill and any enabled context. Codex also receives your configured writing guidance and a list of enabled skill names and descriptions. It can load additional relevant skill instructions even with connected apps off. App reads start off. Each provider remembers its own folder until you clear it. Claude shows the proposed source text before sending. Full screen is optional for each request. A link in your selection remains part of the text even if app reads are off. Review the result before sending.

### Troubleshooting

If the service is missing, install its CLI and sign in. PromptCast checks the ChatGPT and Codex application bundles, common Homebrew locations and the current user's local binary directory. The app uses the CLI’s sign-in, not the presence of an open desktop chat. A missing app connection does not prevent writing. If the writer itself cannot be isolated, the request stops.

## Asking Claude with a skill

Choose **Ask Claude** in the picker or editor. Try a prompt like `$brief summarize the release in two lines` if you have a skill named `brief`. You can also start with `/brief`, `Use brief` or `Use my Text Refinement skill`. Only a leading reference can suggest a skill. A mention later in the text stays part of the prompt.

- **Include** confirms a single match. For duplicate names, use **Choose source**. Hover over the confirmed skill to inspect the file. Changing the draft or action clears the choice.
- **Skip skill** sends the original prompt without skill instructions. A missing explicit reference requires this choice or another action. If an approved file disappears or is disabled before the request, the request stops.
- Picking a skill directly applies it to the selection as quoted text. An embedded prompt or skill reference in that text cannot add another skill.

PromptCast checks the installed plugin list in safe mode. It supports enabled user plugins with the standard `plugins/cache/<marketplace>/<plugin>/<version>/skills/<name>/SKILL.md` layout. Custom plugin paths, project and organization skills, legacy command files and linked skill directories are outside this scope. PromptCast filters personal skills marked off in the user settings and skips skills marked `user-invocable: false` in their frontmatter. This is a local writing-skill list, not a mirror of Claude Code’s complete command menu.

## Compact picker and progress

PromptCast places the picker near your selected words. It uses the pointer when the source app can't report the selection's location. The picker tries below the selection, then above or beside it to stay on the visible display. Scroll the preview to read longer selections and links.

**Ask Codex** or **Ask Claude** is selected as soon as the picker opens. Press Return to use the selection as a prompt, even while skills load. Search text stays in place when the list arrives. Esc clears the filter first. If discovery fails, you can still use Ask or choose **Retry**. The dedicated Refine service still waits for Text Refinement and never runs Ask automatically.

The picker and editor keep the skill list in memory for each provider and the current Codex folder. After a minute, reopening the list shows it immediately and refreshes it in the background for next time. After 30 minutes without a refresh, PromptCast loads a fresh list. To see a new skill right away, click **Refresh skills** beside **Actions** or press **⌘R** in the action list. PromptCast checks that the chosen skill is still enabled and reads its current instructions every time you run it.

In Claude mode, a possible skill request such as “Use brief” waits for the list or an explicit **Skip skill**. If discovery fails, ordinary wording like “Use bullets for the update” offers **Run without a skill** or **Retry**. Explicit references like `$brief`, `/brief` and “Use my brief skill” still require a decision. **Continue as plain text** skips attaching a file and waits for you to run. When the list arrives, a matching name requires confirmation. Ordinary instructions such as “Use bullets” work directly when there is no skill by that name.

While the service works, a typing cat floats without a panel background outside the text field when space permits, near the selection or by the editor’s action button. If only a pointer position is available, the cat moves to the opposite edge of the display. The label shows the provider, elapsed seconds and current activity. It can show loading skills, connecting, checking apps, thinking or writing when those events are available. During quieter periods it shows **Working**. It never displays reasoning text, partial drafts or tool arguments. Click **×** or press **Esc** while the pet has focus to stop. When the full pet cannot fit beside a large selection, a smaller progress control shows the stage, time and Stop button. Drag its label to move it. A selection covering nearly the entire display can still overlap this control. The editor returns to its previous size when the request ends. The animation respects the macOS Reduce Motion setting.

## Personal style and project files in Claude

The picker and editor offer two separate choices for Claude. Both start off and are remembered locally. They apply to Ask Claude, confirmed named skills and directly selected skills. You can use Claude without either.

- **Personal style** offers the `CLAUDE.md` in your Claude configuration directory (normally `~/.claude`). Turn it off to stop reading that file. This is a writing preference, and the file can contain more than writing advice. Review the actual text before sharing.
- **Add folder** remembers a project for Claude independently of Codex. Click the folder name to change it or × to clear it. PromptCast can offer the root `CLAUDE.md` as project guidance and search for relevant excerpts locally. Neither files nor project guidance start checked. Only choose folders you are allowed to read and share.

When either option is active, choose **Review context**. In review, Return searches the folder. Use **Command–Return** to preview in the editor or run and replace in the picker. Expand a row to inspect the exact text. Personal style starts checked if enabled. Select up to three sources in total. Only checked text and its label or relative path are added to your request. The prompt, approved skill and optional screenshot still apply. Uncheck all sources to run without files. **Esc** goes back without sending. The last request in **AI Service & Apps** lists the included sources for this session.

Try asking “What blocks the Friday release?” with a folder containing a release note. Search uses keywords from the input. You can also enter a filename or different keywords and press **Search**. Run a new review to pick up file changes. PromptCast sends the snapshot you reviewed, so a subsequent file edit cannot silently replace its contents.

Search uses the local folder filters below and checks up to 500 candidate files or about 32 MB of text. It shows up to eight matches, with one excerpt of up to 3,000 characters per matching file. It skips hidden items, symlinks, assistant settings folders and common sensitive filenames. Filename filters cannot identify every private file. Guidance must be readable UTF-8 text up to 32 KB. PromptCast does not expand imports or load nested rules. Missing guidance, an unavailable folder or no results leave the option to run without those sources.

## Linked apps in Claude

Choose Claude and open **Apps off** or **AI Service & Apps**. App access starts off. Check each service you want or use **Select All** for the installed clients. Turning off **Use approved apps** pauses access and remembers your choices. **Paused · 1** means one approval is saved and no app can be read. **Deselect All** clears them. These approvals are separate from Codex. PromptCast uses independent command-line clients for these reads. Signing in to Claude Desktop or connecting an app there does not set them up.

| App | Supported link and excerpt | Local setup |
| --- | --- | --- |
| GitHub | A github.com issue or pull request. Title, state and description only. | [GitHub CLI](https://cli.github.com/manual/gh_auth_login) with repository read access |
| Slack | A workspace message permalink, including a reply with a thread timestamp. Only the matching message text. | [Slack CLI with the api command](https://docs.slack.dev/tools/slack-cli/reference/commands/slack_api/) and an authorized bot or user environment available to PromptCast |
| Google Docs | A docs.google.com document link. Plain paragraph text from the main body. | [Google Workspace CLI](https://github.com/googleworkspace/cli#authentication) with document read access |

Use clients approved by your organization. **Setup** opens the relevant documentation. **Refresh** checks for executables in `/opt/homebrew/bin`, `/usr/local/bin`, `~/.local/bin` and `~/.slack/bin`. Installed means the command was found. Access is tested when you fetch. A Finder launch may lack settings available in a Terminal session. Never paste credentials into a prompt. These clients use their own account and logging settings.

1. Include an HTTPS link in the selection or editor. For example, ask “What changed in https://github.com/github/spec-kit/pull/1?” Surrounding smart quotes and matching backticks are accepted. Up to five distinct supported links appear in **Review context**. Unsupported links remain ordinary text. You can switch off **Slack link** for one request.
2. Choose **Fetch** beside an item to read it through its client. PromptCast checks the Slack workspace before requesting a message. It does not search chats, follow links inside results or send your draft to the app. You can stop a fetch or continue without a failed source.
3. Inspect the excerpt, then check it to share with Claude. Each app excerpt starts unchecked and contains up to 4,000 characters of source text. The three-source limit includes personal style and project files. Select **Preview** or **Run & Replace**. With **No excerpts attached**, only the original input, any chosen skill and an optional screenshot are sent. The original input still includes its links.
4. Check **AI Service & Apps** after a successful run to see which apps contributed excerpts. Each new request requires a fresh fetch and review. This works for Ask Claude and both ways of choosing a skill.

## Connected apps and folder context in Codex

Open **Apps off** or **AI Service & Apps…** to see available read-only services. Connect an app in your provider first, then refresh. You can turn on **Use approved apps** first. Until you check a service, the picker shows **Choose apps** and no app can be read. Checking a service authorizes its supported reads and turns on the switch.

**Select All** checks every currently available app and turns on read access. Apps connected later still require approval. **Deselect All** clears all saved approvals, including unavailable apps. To pause reads and keep your choices, turn off **Use approved apps**. These choices are local to this Mac and apply to the picker, full editor and immediate Service. Review approvals after changing CLI accounts. An app’s presence in the inventory does not guarantee access to a particular document.

PromptCast currently supports eligible Codex reads from GitHub, Gmail, Google Drive, Google Calendar, iCloud Calendar, ChatGPT Space and linked Slack messages. It filters the returned inventory and omits unsupported tools. If discovery fails or an approved service is missing, the request continues with the remaining context. Inspect the last request status in the service panel. The editor shows a notice when context was unavailable. No app reads are needed to use your Codex skills.

Click **Add folder** in the picker or editor. PromptCast remembers the path across requests and restarts. Click the folder name to change it or the × to clear it. Hover to see its full path. The same folder and saved app approvals also apply to the immediate **Refine Text with PromptCast** service. Use **Rewrite with PromptCast** to adjust context first.

Codex can search filenames and file text and read relevant excerpts. Supported formats include source code, Markdown, text, CSV, JSON, RTF and PDFs with text. PromptCast skips hidden items, symlinks, several common build and dependency directories, common credential filenames and files over 4 MB. It indexes up to 10,000 files and scans up to about 32 MB per search. Choose a focused project folder that is safe to share. Matches, file text and connected app results may be sent to Codex. No folder is selected on first use.

Every Codex action starts a fresh writing thread, even with apps off. PromptCast checks that the writer has apps and web search disabled and no enabled MCP servers before submitting text. An isolated process provides approved read operations. A separate discovery process reads skill metadata without a model turn. The selected folder is accessible through bounded, read-only search and excerpt tools. Its root AGENTS.override.md or AGENTS.md supplies writing conventions. Never select a folder containing material you cannot share.

## Right-click actions

Select text in an editable field and right-click it. In apps that expose macOS **Services**, you can choose either action. Some apps also list **Services** under the app name in the menu bar.

- **Rewrite with PromptCast** opens the picker. Use the selected text as your prompt or choose one of your skills. Check **Full screen** if you want to share the main display with the selected service for that request.
- **Refine Text with PromptCast** uses your `text-refinement` skill immediately unless Claude context is enabled, in which case it opens the same review first. It returns the rewrite to the same field. This action never attaches a screenshot. If the skill is missing, the picker names the active provider. Choose another installed skill or switch to Ask, then confirm your choice. No substitute runs automatically.

The app passes selected text to PromptCast and receives the result through a dedicated Services pasteboard. Services works without Accessibility permission and has a 165-second limit including time to choose an action. If an app has its own context menu without Services, use the PromptCast keyboard shortcut.

The host can reject the returned edit without telling PromptCast. For one minute after a Service returns an answer, the editor and menu bar offer **Copy last answer**. Only that click copies the answer to the general clipboard. Check the original field before pasting. The answer and its link references stay in memory until copied, dismissed, replaced by another Service answer, expired or the app quits.

## Links in your selection

PromptCast passes HTTP and HTTPS destinations alongside the displayed link text. Check the preview for the URL before you run. PromptCast uses macOS link attributes and, in Slack, can issue Copy to recover a message link from the selected text. This can update the clipboard even if you cancel. Services and **Use clipboard** also accept rich text and HTML. When the source provides only a label, PromptCast cannot infer its URL.

PromptCast offers rich text with clickable links and a plain version with the full URLs. The receiving app chooses the format. For a direct or named skill that adds, changes, removes or repeats a detected URL, the picker shows the result first. Press **⌘L** or choose **Review links** to see every detected addition, removal and repetition, including queries and fragments. Above 256 links, check the full result manually. A known labelled destination retains terminal punctuation. Ambiguous punctuation in a query or fragment can also trigger review. Ordinary Ask prompts can return new links directly. Choose **Replace anyway** for an intentional change, copy the result or cancel. Preserving links requires no app connection or page fetch.

### Ask about a linked Slack message

Approve Slack in **AI Service & Apps…** if it is available. Include a Slack message link in your selection and choose a skill or the prompt action. The **Slack link** control applies to both. Uncheck it to exclude Slack reads for this request. Other approved apps remain available.

PromptCast recognizes up to five distinct HTTPS message links of the form https://workspace.slack.com/archives/CHANNEL/pTIMESTAMP, including replies with a thread_ts query. It uses the signed-in Codex app server’s read-only Slack thread tool and passes only the matching message text and reference to the writing step. General Slack search is disabled. Only messages matching a selected link are included.

When a requested Slack message cannot be read, PromptCast continues with available context and asks you to review the result before replacement. Review the result before using it. You can supply relevant text manually if needed.

## Including a screenshot

**Full screen** starts unchecked in the picker and full editor. Leave it off to exclude screenshots. When checked, the editor action or **Run & Replace** hides PromptCast, captures the entire main display once, and sends the screenshot with the text to the selected service. No area selection or preview is required. Close or hide anything private on that screen first. Only the text result goes back to your draft.

macOS may ask for screen recording access. If capture fails, the request stops. The toggle resets after each request, so choose it again if you retry with a screenshot. **Retry replacement** uses the existing result without capturing anything. PromptCast removes temporary images after capture and on normal request completion.

If capture fails after an update even though the switch is on, the permission may belong to an older build. Quit PromptCast. In **System Settings → Privacy & Security → Screen & System Audio Recording**, remove the old PromptCast entry and add the installed copy from `~/Applications/PromptCast.app`. Reopen PromptCast. This permission is separate from selection access.

To draft a reply using a visible conversation, select a question such as “What should I reply?”, choose **Ask Codex** or **Ask Claude**, check **Full screen** and click **Run & Replace**. Keep the conversation visible on the main display.

## Replacing a selection

1. In the cat menu choose **Shortcut Setup… → How it works → Open System Settings…**. Only if you want to enable global selection access, turn on PromptCast in **System Settings → Privacy & Security → Device Control and Data Access** (called **Accessibility** on some macOS versions). If macOS offers app-specific access, choose only the editors you use. Some upgrades show earlier grants under **System & App Protection Override**. Check the entry for the installed copy using **Show this copy in Finder**. Choose **Recheck Selection Access…** in the cat menu, then test a disposable selection in each editor. This check reports general access, not each editor’s permissions. Screen recording is separate and optional.
2. In a chat composer or another editable field, select the words to replace. Press your PromptCast shortcut (**Control–Option–Space** by default) or use **Use Selected Text** in the menu bar. The action picker shows a scrollable preview of your selection. A minimized draft stays separate.
3. Choose **Ask Codex** or **Ask Claude** to answer the selected question or follow its instructions. For a saved action, type to filter skills, then use **↑** or **↓** to choose one. You can also click a row.
4. Click **Run & Replace** or press Return. Keep the original selection in place. The output normally replaces the selection immediately. Review warnings about changed links or missing context before approving replacement. Check your draft before sending it. PromptCast never presses Return in the chat. Esc clears a search, closes an unfiltered picker or stops a running request.

The shortcut checks the app, field, selected text and, when available, the window and range. PromptCast puts the result on the clipboard and invokes Paste so web editors receive a paste event. It never sends the message. It checks for the expected text twice before dismissing the result. If the selection changes before Paste, PromptCast copies the result once. If the edit cannot be confirmed, it leaves the existing result on the clipboard. Check the field before pasting with **⌘V**. If copying fails or the clipboard changes during verification, PromptCast keeps the result available for recovery.

The clipboard can change during capture and replacement. Rich text, links and mentions may lose their styling. The Services route returns the result directly to the requesting app, which controls insertion. It does not use the shortcut’s field verification.

## Optional full editor

**Open PromptCast** in the menu bar opens the full editor for manual input, preview or clipboard use. Choose **Ask Codex** or **Ask Claude** and type your prompt, or click the action name to search for a skill. Return confirms the highlighted action in this list. **Command–K** switches between prompt mode and text refinement without clearing your text. Press **Command–Return** or click **Refine**, **Ask Codex**, **Ask Claude** or **Apply skill** to preview the result. You can edit it before copying or replacing. **Esc** goes back. PromptCast does not start at login by default.

## Minimizing the editor

Click the yellow window button or press **Command–M**. Your draft and result stay in the editor while minimized. A running request continues. Choose **Open PromptCast** from the menu bar to restore the same window. If PromptCast can’t read a new selection, you can choose **Restore Editor** from the alert. **Command–W** closes the editor and clears the draft.

## Checking a finished request

The editor shows the skill and its origin, a file count and an app count above the result. Click the row for details. After in-place replacement, open the cat menu for the last successful request. Only short names and counts appear there. The summary stays in memory for this session.

- Claude counts checked files, including personal style and project guidance. Each checked app excerpt counts separately. A URL alone or a fetched but unchecked item adds zero excerpts.
- Codex counts distinct files opened through folder reads and distinct apps used. Guidance and folder searches appear separately. The skill list reflects loaded instructions. For requests in the editor and picker, Codex also receives the available skill inventory.
- A screenshot appears in the details only if one was included.

## Changing the shortcut

Click the cat icon in the menu bar and choose **Change Shortcut…**. If selection access is available, you can also click the keys at the top right of the editor. Press your preferred combination, then click **Save**. Include Control, Option or Command. Choose an unused combination because global shortcuts can override shortcuts in other apps. **Restore Default** switches back to Control–Option–Space. PromptCast remembers your choice after quitting.

## What runs

- **Codex** uses your CLI’s configured model and requests high reasoning effort for prompts and skills. It loads local CLI writing instructions and personal guidance from AGENTS.override.md or AGENTS.md in the Codex home if present. It does not import desktop conversations, memories or unrelated chats.
- **Codex skills** come from the CLI’s enabled personal, project and plugin entries. The personal text-refinement skill is pinned immediately below Ask. Plugin labels identify their source. Hover over an action to inspect its path. PromptCast checks the chosen file against a fresh inventory and includes the full SKILL.md. Either action can request additional enabled instructions by ID. These are text-only skills. Scripts, plugin actions and additional skill reference files are not executed or loaded.
- **Claude** uses Claude Code in safe mode with tools, MCP, slash commands and session persistence disabled. PromptCast sends your prompt or selected text, the full text of one confirmed SKILL.md if chosen, any checked context snapshots and an optional screen image. Claude receives no skill inventory, absolute project root or search results you left unchecked from discovery. PromptCast fetches approved links before starting Claude. The Claude writer cannot fetch other content, run scripts or read Codex guidance or folders. The saved Codex folder is retained when switching back.
- Every request uses a private temporary directory and standard input. PromptCast stores no draft history. The selected CLI and account policies still apply. Clipboard managers can retain copied text. The encoded request including an explicit skill is limited to 256 KB. A writing request has a 120-second timeout.

## Optional starter skill

If you want a sample writing skill, run `./Tools/install-example.sh` separately. It copies the [Text Refinement example](Examples/text-refinement/SKILL.md) to `~/.agents/skills/text-refinement/SKILL.md` only if neither `~/.agents/skills` nor `~/.codex/skills` already has a `text-refinement` entry. The local copy is independent of this repository. The immediate **Refine Text with PromptCast** Service requires an available `text-refinement` skill.

## Development

The default tests run offline. The optional live suite uses your signed-in Codex account and expects an enabled `text-refinement` skill that behaves like the starter. It sends synthetic text, a generated image and sample folder content, along with applicable CLI guidance and skill information. It can use your provider quota. Quit PromptCast before replacing it.

The app targets macOS 14 and later. The release review used macOS 27.0.1 and Swift 6.2.3 on Apple silicon. Live Codex checks used CLI 0.177.4. Claude Code 2.1.220 was checked for command availability with simulated response tests. A Claude Desktop login alone does not establish Claude Code access. A public GitHub pull request was fetched through gh and held for review. Live Claude responses, Slack reads and Google Docs reads remain unverified. The Codex integration uses the experimental app-server interface, so CLI compatibility may vary.

```sh
./test.sh
./test.sh --ui    # adds foreground picker tests with synthetic responses
./test.sh --live  # sends test prompts, a synthetic image and sample folder content to Codex
./build.sh --install
open "$HOME/Applications/PromptCast.app"
```

To create a universal disk image, run `./Tools/package-dmg.sh`. It builds both architectures in a temporary directory, verifies the app and image, and prints the SHA-256 digest and output path under `.build/`. Move an existing image aside before packaging the same build again.

By default the build uses an ad hoc signature. To test with a consistent signing identity, use an existing approved Mac code signing identity by setting `PROMPTCAST_SIGN_IDENTITY` to its exact name or fingerprint in your local shell before running `./build.sh`. Signing failures stop the build. No certificate or key belongs in this repository. Use the same approved identity and a dedicated test location across builds. Keep the installed app untouched. Quit other copies after saving drafts and open the exact test bundle. For repeat trials reuse it without moving or rebuilding it. Verify **Show this copy in Finder** and the recorded build and registration. A successful signature check alone cannot establish selection access.

The internal bundle identifier and folder preference key retain the original names for compatibility with earlier installations. After a rebuild, recheck selection access for the exact copy. Screen recording is separate and optional. To uninstall, quit from the menu bar and remove the app from Accessibility if enabled. For Homebrew, use `brew uninstall promptcast`. For a manual installation, move PromptCast.app from its Applications folder to the Trash.

## Landing page development

From a full checkout, run `Tests/InstallerTest.sh` for synthetic preflight failures. Add `--build` for an isolated installation in a temporary home. The test never launches the app. Tests assume an ordinary macOS user with developer tools.

The static site lives in [Docs](Docs/index.html). The interactive demo uses the examples in [examples.js](Docs/examples.js). The narrated walkthrough, poster, and English captions live in [Docs/Demo](Docs/Demo). Update the version, build and SHA-256 pins in `Docs/release.js` after packaging the source ZIP and DMG. The source kit excludes Docs to avoid a circular checksum. With both assets and SHA256SUMS.txt in one folder, run `python3 Tools/prepare-site.py --preview /path/to/folder` (Python 3.9+). Open `.build/preview/index.html`. The offline preview bundles both downloads. Its prompts use the supplied ZIP. For browser checks use `python3 Tests/SiteTest.py` with Playwright and Chrome installed.

The [public landing page](https://israelsach.github.io/PromptCast/) is served from the root of the `gh-pages` branch. After publishing the reviewed release assets, run `python3 Tools/prepare-site.py --pages` from a clean checkout. It verifies both public GitHub downloads against the pinned digests and checksum file. Review the generated files, then copy the contents of `.build/pages/` into a separate checkout of `gh-pages`. Preserve `.nojekyll` and the separate `preview/` directory. Review the diff, commit and push normally. Never deploy the offline preview. The hosted prompts download the exact release from GitHub.

The [optional Actions template](Docs/install-page.yml.example) is inactive. Changing to an Actions deployment would require installing that workflow and switching the repository’s Pages source.

## Testing web editors

Run `zsh Tests/build-composer.sh` and open `.build/WebComposer.app` to use the local test editor. **Select middle sentence** highlights only the text between the separators. Run PromptCast and confirm that both the visible field and the saved draft change, with one paste and one accepted change. Reset, enable **Reject edits**, reselect the middle, and run the global shortcut again. Expect zero accepted changes and a closed picker. Disable rejection, reselect the original words, and press **⌘V** to verify the copied result. Use **Select a linked prompt** for a separate ordinary paste and Services trial. Press **⌘Z** once after each edit. The fixture checks both draft values and hyperlink targets and reports **Original draft and links restored**. Press **⇧⌘Z** to redo. For an automated local edit and menu check, run `.build/WebComposer.app/Contents/MacOS/WebComposer --check-undo`. This check bypasses Services and the general clipboard. The local fixture makes no network requests. Running the skill sends the sample to the chosen service.
