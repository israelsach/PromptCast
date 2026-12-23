import SwiftUI
import AppKit

final class ServiceSettings: ObservableObject {
    static let shared = ServiceSettings()
    @Published private(set) var provider = Provider.current
    @Published private(set) var available = Set<String>()
    @Published private(set) var approved = Set(UserDefaults.standard.stringArray(forKey:"PromptCastApprovedApps") ?? [])
    @Published private(set) var status = [Provider:String]()
    @Published private(set) var loading = false
    @Published var message = ""
    @Published var lastRun = ""
    @Published var useApps = UserDefaults.standard.bool(forKey:"PromptCastUseApps") {
        didSet { UserDefaults.standard.set(useApps,forKey:"PromptCastUseApps") }
    }
    var effective: Set<String> { provider == .codex && useApps ? approved : [] }
    var appHint: String {
        if approved.isEmpty {
            if available.isEmpty {
                return loading ? "Checking for connected apps…" : "No apps selected. Codex can still write without them."
            }
            return useApps
                ? "Select an app below to allow read-only access. No apps have access yet."
                : "Check an app below to turn on read-only access. The switch alone grants no access."
        }
        return useApps
            ? "Codex can read only checked apps. Turn off the switch to pause access and keep your choices."
            : "Access is paused. Turn on the switch to use your checked apps again."
    }
    var folder: URL? {
        let path = UserDefaults.standard.string(forKey:ContextOptions.folderKey) ?? ""
        return provider == .codex && !path.isEmpty ? URL(fileURLWithPath:path,isDirectory:true) : nil
    }

    func choose(_ value: Provider) {
        guard status[value] == "Signed in", value != provider else { return }
        UserDefaults.standard.set(value.rawValue,forKey:Provider.key)
        provider = value
        lastRun = ""
        message = ""
    }
    func allow(_ services: Set<String>, _ on: Bool) {
        if on {
            // Save only the currently available IDs. A refresh never approves new apps.
            let additions = services.intersection(available)
            guard !additions.isEmpty else { return }
            approved.formUnion(additions)
            useApps = true
        } else {
            approved.subtract(services)
            if approved.isEmpty { useApps = false }
        }
        UserDefaults.standard.set(approved.sorted(),forKey:"PromptCastApprovedApps")
    }
    func refresh() {
        guard !loading else { return }
        loading = true
        message = ""
        DispatchQueue.global(qos:.userInitiated).async {
            var states = [Provider:String]()
            for p in Provider.allCases {
                do { states[p] = try p.signedIn() ? "Signed in" : "Sign in required" }
                catch { states[p] = "CLI not found" }
            }
            let result = states[.codex] == "Signed in" ? try? ContextServer.discover(apps:true).services : nil
            let finalStates = states
            RunLoop.main.perform(inModes:[.default,.modalPanel]) {
                self.status = finalStates
                self.available = result ?? []
                self.loading = false
            }
        }
    }
    func signIn(_ p: Provider) {
        do {
            let program = try p.executable().path.replacingOccurrences(of:"'",with:"'\\''")
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent("PromptCast-login-" + UUID().uuidString)
            try FileManager.default.createDirectory(at:directory,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
            let script = directory.appendingPathComponent("Sign in to " + p.rawValue + ".command")
            let command = "#!/bin/zsh\ncd \"$HOME\"\nexec '" + program + "' " + p.login.joined(separator:" ") + "\n"
            try command.write(to:script,atomically:true,encoding:.utf8)
            try FileManager.default.setAttributes([.posixPermissions:0o700],ofItemAtPath:script.path)
            defer { DispatchQueue.global().asyncAfter(deadline:.now()+90) { try? FileManager.default.removeItem(at:directory) } }
            guard NSWorkspace.shared.open(script) else { throw DraftError("Run " + p.rawValue.lowercased() + " " + p.login.joined(separator:" ") + " in Terminal.") }
            message = "Finish signing in through Terminal, then click Refresh."
        } catch { message = error.localizedDescription }
    }
    func record(_ run: CodexRun) {
        let reads = run.usedServices.compactMap { AppCatalog.supported[$0] }.sorted()
        lastRun = !run.contextNotice.isEmpty ? run.contextNotice : reads.isEmpty ? "Last request used no connected apps." : "Last request used " + reads.joined(separator:", ") + "."
    }
}

struct ServicePanel: View {
    @ObservedObject var settings = ServiceSettings.shared
    var appsOnly = false
    var done: () -> Void
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            HStack {
                Text(appsOnly ? "Connected apps" : "AI Service & Apps").font(.system(size:16,weight:.semibold))
                Spacer()
                if settings.loading { ProgressView().controlSize(.small) }
                Button("Refresh") { settings.refresh() }.disabled(settings.loading)
                Button("Done",action:done).keyboardShortcut(.cancelAction)
            }
            if !appsOnly {
                ForEach(Provider.allCases,id:\.self) { p in
                    HStack {
                        Image(systemName:settings.provider == p ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(settings.provider == p ? Ink.active : Ink.faint)
                        Text(p.rawValue).fontWeight(.medium)
                        Spacer()
                        Text(settings.status[p] ?? "Checking…").foregroundStyle(Ink.secondary)
                        if settings.status[p] == "Sign in required" {
                            Button("Sign in…") { settings.signIn(p) }
                        } else if settings.status[p] == "CLI not found" {
                            Text(p == .codex ? "Install Codex CLI" : "Install Claude Code").font(.caption)
                        } else if p != settings.provider {
                            Button("Use " + p.rawValue) { settings.choose(p) }.disabled(settings.status[p] != "Signed in")
                        }
                    }
                }
                Text("The selected service receives your input and chosen skill. Sign-in runs through its own CLI in Terminal.")
                    .font(.caption).foregroundStyle(Ink.secondary)
                Rule()
            }
            if settings.provider == .codex {
                HStack(spacing:0) {
                    Toggle("Use approved apps",isOn:$settings.useApps)
                        .toggleStyle(.switch).controlSize(.small).fixedSize()
                    Spacer(minLength:8)
                    HStack(spacing:10) {
                        let allSelected = settings.loading || settings.available.isSubset(of:settings.approved)
                        Button("Select All") { settings.allow(settings.available, true) }
                            .disabled(allSelected).foregroundStyle(allSelected ? Ink.faint : Ink.accent)
                            .help("Allow read-only access to all currently available apps")
                        Button("Deselect All") { settings.allow(settings.approved, false) }
                            .disabled(settings.approved.isEmpty)
                            .foregroundStyle(settings.approved.isEmpty ? Ink.faint : Ink.accent)
                            .help("Clear all saved app approvals, including unavailable apps")
                    }
                    .buttonStyle(.plain).font(.system(size:12,weight:.medium)).fixedSize()
                }
                Text(settings.appHint)
                    .font(.caption).foregroundStyle(settings.useApps && settings.approved.isEmpty ? Ink.active : Ink.secondary)
                    .fixedSize(horizontal:false,vertical:true)
                ForEach(settings.available.union(settings.approved).sorted(),id:\.self) { id in
                    HStack {
                        Toggle(AppCatalog.supported[id] ?? id,isOn:Binding(get:{ settings.approved.contains(id) },set:{ settings.allow([id],$0) }))
                            .toggleStyle(.checkbox)
                        Spacer()
                        Text(settings.loading ? "Checking…" : !settings.available.contains(id) ? "Unavailable" :
                             id == "slack" ? "Linked messages only" : "Read only")
                            .font(.caption).foregroundStyle(Ink.secondary)
                    }
                }
                Text("Connect more apps in ChatGPT settings, then refresh. Unavailable apps are skipped.")
                    .font(.caption).foregroundStyle(Ink.secondary)
            } else {
                Text("Claude uses Claude Code and local writing skills. Codex apps, preferences and folder access stay separate. Full screen is optional.")
                    .font(.callout).foregroundStyle(Ink.secondary)
            }
            if !settings.message.isEmpty { Text(settings.message).foregroundStyle(Ink.coral).font(.caption) }
            if !settings.lastRun.isEmpty { Text(settings.lastRun).foregroundStyle(Ink.secondary).font(.caption) }
        }
        .font(.system(size:13)).padding(18).frame(width:370).fixedSize(horizontal:false,vertical:true)
        .environment(\.colorScheme,.dark).onAppear { settings.refresh() }
    }
}

struct ProviderButton: View {
    @ObservedObject var settings = ServiceSettings.shared
    @State private var open = false
    var body: some View {
        Button { open = true } label: {
            HStack(spacing:5) {
                Image(systemName:"slider.horizontal.3")
                Text(settings.provider.rawValue)
                Image(systemName:"chevron.down").font(.system(size:9))
            }.font(.system(size:12,weight:.medium))
        }.buttonStyle(QuietButton()).accessibilityLabel("AI Service & Apps, " + settings.provider.rawValue)
            .popover(isPresented:$open) { ServicePanel { open = false } }
    }
}
