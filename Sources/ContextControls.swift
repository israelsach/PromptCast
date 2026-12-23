import AppKit
import SwiftUI

extension ContextOptions {
    // Keep the existing preferences key across product renames.
    static let folderKey = "DraftKeyContextFolder"

    static func selected() -> ContextOptions {
        let settings = ServiceSettings.shared
        return ContextOptions(apps:!settings.effective.isEmpty, folder:settings.folder,
                              provider:settings.provider,approved:settings.effective)
    }
}

struct ContextControls: View {
    @ObservedObject var settings = ServiceSettings.shared
    @State private var choosing = false
    @Binding var screen: Bool
    @Binding var slack: Bool
    let text: String
    let mode: String
    @AppStorage(ContextOptions.folderKey) private var path = ""

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = false
        panel.prompt = "Use Folder"
        panel.message = "Codex can read relevant files here for future prompts and skills until you clear this folder."
        panel.level = .modalPanel
        if !path.isEmpty { panel.directoryURL = URL(fileURLWithPath: path, isDirectory: true) }
        if panel.runModal() == .OK, let url = panel.url {
            path = url.standardizedFileURL.resolvingSymlinksInPath().path
        }
    }

    var body: some View {
        let codex = settings.provider == .codex
        let apps = !settings.effective.isEmpty
        let appLabel = apps ? "Apps · " + String(settings.effective.count) : settings.useApps ? "Choose apps" : "Apps off"
        let links = settings.effective.contains("slack") ? SlackLink.inPrompt(text).count : 0
        VStack(alignment:.leading,spacing:9) {
            HStack(spacing:6) {
                if codex {
                    Button { choosing = true } label: {
                        HStack(spacing:4) {
                            Image(systemName:"square.grid.2x2")
                            Text(appLabel)
                            Image(systemName:"chevron.down").font(.system(size:8))
                        }.contextTag(selected:apps,color:Ink.active)
                    }.buttonStyle(.plain).accessibilityLabel("Connected apps, " + (apps ? String(settings.effective.count) + " allowed" : settings.useApps ? "none selected" : "off"))
                        .help("Choose which connected apps can provide read-only context")
                        .popover(isPresented:$choosing) { ServicePanel(appsOnly:true) { choosing = false } }
                } else {
                    Text("Apps unavailable").font(.caption).foregroundStyle(Ink.faint)
                }
                Toggle("Full screen",isOn:$screen)
                    .toggleStyle(ContextSwitch(symbol:"display",color:Ink.coral))
                    .help("Send one screenshot of the main display to the selected service.")
                if links > 0 {
                    Toggle(links == 1 ? "Slack link" : "\(links) Slack links",isOn:$slack)
                        .toggleStyle(ContextSwitch(symbol:"link",color:Ink.active))
                        .help("Include linked Slack messages. Turn off to exclude Slack from this request.")
                }
                if codex { HStack(spacing:7) {
                    Button(action:chooseFolder) {
                        Label(path.isEmpty ? "Add folder" : URL(fileURLWithPath:path).lastPathComponent,systemImage:path.isEmpty ? "folder.badge.plus" : "folder.fill")
                            .lineLimit(1).truncationMode(.middle)
                    }.help(path.isEmpty ? "Use files in a folder until cleared" : "Change folder · \(path)")
                    if !path.isEmpty {
                        Button { path = "" } label: {
                            Image(systemName:"xmark.circle.fill").accessibilityLabel("Clear folder")
                        }.help("Stop using this folder")
                    }
                }.buttonStyle(.plain).contextTag(selected:!path.isEmpty,color:Ink.accent) }
                Spacer(minLength:0)
            }
            if screen || ((!apps || !slack || !settings.effective.contains("slack")) && !SlackLink.inPrompt(text).isEmpty) {
                Text(screen ? settings.provider.rawValue + " will receive a screenshot of your main display." : "Slack links are included as text only.")
                    .font(.system(size:12)).foregroundStyle(screen ? Ink.coral : Ink.secondary)
            }
        }.padding(.horizontal,14).padding(.vertical,9)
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
