import AppKit
import SwiftUI

extension ContextOptions {
    // Keep the existing preferences key across product renames.
    static let folderKey = "DraftKeyContextFolder"

    static func selected(_ sources: [ClaudeSource] = []) -> ContextOptions {
        let settings = ServiceSettings.shared
        return ContextOptions(apps:!settings.effective.isEmpty, folder:settings.folder,
                              provider:settings.provider,approved:settings.effective,
                              claudeSources:settings.provider == .claude ? sources : [],
                              claudeApps:settings.provider == .claude ? settings.claudeApps.effective : [])
    }
}

struct ContextControls: View {
    @ObservedObject var settings = ServiceSettings.shared
    @State private var choosing = false
    @Binding var screen: Bool
    @Binding var slack: Bool
    @Binding var choice: ClaudePrompt.Choice?
    let text: String
    let mode: String
    let skills: [Skill]
    let phase: SkillLoader.Phase
    @AppStorage(ContextOptions.folderKey) private var codexPath = ""
    private var path: String { settings.provider == .claude ? settings.claudeFolderPath : codexPath }

    private func setFolder(_ value: String) {
        if settings.provider == .claude { settings.claudeFolderPath = value }
        else { codexPath = value }
    }

    private func chooseFolder() {
        let provider = settings.provider
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        panel.prompt = "Use Folder"
        panel.message = provider == .claude
            ? "PromptCast will search this folder locally and remember it for Claude. Review excerpts before sharing."
            : "Codex can read relevant files here for future prompts and skills until you clear this folder."
        panel.level = .modalPanel
        if !path.isEmpty { panel.directoryURL = URL(fileURLWithPath: path, isDirectory: true) }
        if panel.runModal() == .OK, let url = panel.url, provider == settings.provider {
            setFolder(url.standardizedFileURL.resolvingSymlinksInPath().path)
        }
    }

    var body: some View {
        let codex = settings.provider == .codex
        let count = codex ? settings.effective.count : settings.claudeApps.effective.count
        let enabled = codex ? settings.useApps : settings.claudeApps.enabled
        let apps = count > 0
        let remembered = codex ? settings.approved.count : settings.claudeApps.approved.count
        let appLabel = apps ? "Apps · \(count)" : enabled ? "Choose apps" :
            remembered > 0 ? "Paused · \(remembered)" : "Apps off"
        let allowSlack = codex ? settings.effective.contains("slack") : settings.claudeApps.effective.contains(.slack)
        let links = allowSlack ? SlackLink.inPrompt(text).count : 0
        VStack(alignment:.leading,spacing:9) {
            HStack(spacing:6) {
                Button { choosing = true } label: {
                    HStack(spacing:4) {
                        Image(systemName:"square.grid.2x2")
                        ViewThatFits(in:.horizontal) {
                            Text(settings.provider.rawValue + " · " + appLabel).fixedSize()
                            Text(appLabel).fixedSize()
                        }
                        Image(systemName:"chevron.down").font(.system(size:8))
                    }.contextTag(selected:apps,color:Ink.active).layoutPriority(1)
                }.buttonStyle(.plain).accessibilityLabel(settings.provider.rawValue + " connected apps, " + (apps ? String(count) + " allowed" : !enabled && remembered > 0 ? "Paused, \(remembered) remembered" : appLabel))
                    .help(!enabled && remembered > 0 ? "App access paused. \(remembered) approvals remembered." : "Choose which connected apps can provide read-only context")
                    .popover(isPresented:$choosing) { ServicePanel(appsOnly:true) { choosing = false } }
                if !codex {
                    Toggle("Personal style",isOn:$settings.claudeGuidance)
                        .toggleStyle(ContextSwitch(symbol:"person",color:Ink.active))
                        .help("Review your personal CLAUDE.md before sharing. This choice is remembered for Claude.")
                }
                Toggle("Full screen",isOn:$screen)
                    .toggleStyle(ContextSwitch(symbol:"display",color:Ink.coral))
                    .help("Send one screenshot of the main display to the selected service.")
                if codex && links > 0 {
                    Toggle(links == 1 ? "Slack link" : "\(links) Slack links",isOn:$slack)
                        .toggleStyle(ContextSwitch(symbol:"link",color:Ink.active))
                        .help("Include linked Slack messages. Turn off to exclude Slack from this request.")
                }
                HStack(spacing:7) {
                    Button(action:chooseFolder) {
                        Label(path.isEmpty ? "Add folder" : URL(fileURLWithPath:path).lastPathComponent,systemImage:path.isEmpty ? "folder.badge.plus" : "folder.fill")
                            .lineLimit(1).truncationMode(.middle)
                    }.help(path.isEmpty ? "Use files in a folder until cleared" : "Change folder · \(path)")
                    if !path.isEmpty {
                        Button { setFolder("") } label: {
                            Image(systemName:"xmark.circle.fill").accessibilityLabel("Clear folder")
                        }.help("Stop using this folder")
                    }
                }.buttonStyle(.plain).contextTag(selected:!path.isEmpty,color:Ink.accent)
                Spacer(minLength:0)
            }
            if !codex && (links > 0 || choice != nil || (!mode.isEmpty && mode != Transform.asPrompt)) {
                HStack(spacing:6) {
                    if links > 0 {
                        Toggle("Slack link",isOn:$slack)
                            .toggleStyle(ContextSwitch(symbol:"link",color:Ink.active))
                            .help("Offer linked messages for manual fetching. Turn off to skip Slack.")
                    }
                    if let file = skills.first(where:{ $0.id == mode || choice == .file($0.file) }) {
                        let name = file.file.deletingLastPathComponent().lastPathComponent
                        Label(name + " · " + (file.claudeSource ?? "Local"),systemImage:"checkmark")
                            .lineLimit(1).truncationMode(.middle).contextTag(selected:true,color:Ink.active)
                            .help(file.file.path)
                    } else if mode == Transform.asPrompt && choice == .textOnly {
                        Text("No skill").contextTag(selected:false,color:Ink.secondary)
                    }
                    if choice != nil {
                        Button("Change") { choice = nil }.buttonStyle(.plain).foregroundStyle(Ink.accent)
                            .font(.caption).fixedSize().help("Change the skill for this prompt")
                    }
                }
            }
            if !codex, mode == Transform.asPrompt, choice == nil, let proposal = ClaudePrompt(text,skills:skills,catalogPending:phase == .loading) {
                skillApproval(proposal)
            }
            if !codex, apps, text.contains("https://"),
               ClaudeAppLink.inPrompt(text,allowed:settings.claudeApps.effective).isEmpty {
                Text("No supported links for approved apps. URLs stay in your prompt.")
                    .font(.system(size:12)).foregroundStyle(Ink.secondary)
            }
            if screen || ((!apps || !slack || !allowSlack) && !SlackLink.inPrompt(text).isEmpty) {
                Text(screen ? settings.provider.rawValue + " will receive a screenshot of your main display." : "Slack links are included as text only.")
                    .font(.system(size:12)).foregroundStyle(screen ? Ink.coral : Ink.secondary)
            }
        }.padding(.horizontal,14).padding(.vertical,9)
    }

    private func skillApproval(_ proposal: ClaudePrompt) -> some View {
        HStack(spacing:8) {
            if phase == .loading {
                Text("Checking skill…").foregroundStyle(Ink.secondary)
            } else {
                if proposal.matches.isEmpty {
                    Text((phase == .failed ? "Couldn’t check " : "No enabled writing skill · ") + proposal.name).foregroundStyle(Ink.coral).truncationMode(.middle)
                } else if let skill = proposal.matches.first, proposal.matches.count == 1 {
                    Button { choice = .file(skill.file) } label: {
                        Label("Include " + skill.file.deletingLastPathComponent().lastPathComponent + " · " +
                              (skill.claudeSource ?? "Local"),systemImage:"plus")
                            .truncationMode(.middle).contextTag(selected:true,color:Ink.accent)
                    }.help(skill.file.path).keyboardShortcut("1",modifiers:.command)
                } else {
                    Text("$" + proposal.name).truncationMode(.middle).foregroundStyle(Ink.secondary)
                    Menu("Choose source…") {
                        ForEach(proposal.matches) { skill in
                            Button(skill.claudeSource ?? skill.id) { choice = .file(skill.file) }
                                .help(skill.file.path)
                        }
                    }.fixedSize()
                }
            }
            Button { choice = .textOnly } label: {
                Text(phase == .failed ? "Continue as plain text" : "Skip skill").contextTag(selected:false,color:Ink.secondary)
            }.fixedSize().keyboardShortcut("0",modifiers:.command)
                .help("Send the original prompt without attaching any skill instructions.")
        }
        .font(.system(size:12,weight:.medium)).lineLimit(1)
        .buttonStyle(.plain).tint(Ink.accent)
    }
}

private struct ContextSwitch: ToggleStyle {
    let symbol: String
    let color: Color
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing:4) {
                Image(systemName:symbol)
                configuration.label
                if configuration.isOn { Image(systemName:"checkmark").font(.system(size:10,weight:.bold)) }
            }.contextTag(selected:configuration.isOn,color:color)
        }.buttonStyle(.plain).fixedSize().accessibilityValue(configuration.isOn ? "On" : "Off")
    }
}

private extension View {
    func contextTag(selected: Bool, color: Color) -> some View {
        self.font(.system(size:11.5,weight:.medium))
            .foregroundStyle(selected ? color : Ink.secondary)
            .padding(.horizontal,8).frame(height:26)
            .background(selected ? color.opacity(0.1) : .white.opacity(0.04),in:RoundedRectangle(cornerRadius:8))
            .overlay(RoundedRectangle(cornerRadius:8).strokeBorder(selected ? color.opacity(0.24) : Ink.line))
            .contentShape(Rectangle())
    }
}
