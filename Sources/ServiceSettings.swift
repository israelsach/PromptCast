import SwiftUI
import AppKit

// The receipt belongs to the completed request. Keep only display metadata,
// never URLs, directories, queries, excerpt bodies or references to the run.
struct RequestReceipt: Equatable {
    let provider: Provider
    let skills: [String]
    let files: [String]
    let apps: [String]
    let excerptCount: Int
    let other: [String]

    init(_ run: CodexRun) {
        provider = run.activity.provider
        var seen = Set<URL>()
        skills = run.loadedSkills.filter { seen.insert($0.file).inserted }.map { skill in
            let origin = skill.claudeSource ?? Commands.sourceLabel(skill.id,among:run.loadedSkills)
            let name = skill.id.components(separatedBy:" · ")[0]
            return Self.display(name) + " (" + Self.display(origin) + ")"
        }
        files = run.sharedFiles.map(Self.display)
        apps = run.usedServices.compactMap { name in
            AppCatalog.supported[name] ?? ClaudeApp.allCases.first(where:{ $0.name == name })?.name
        }.sorted()
        excerptCount = run.sharedAppExcerpts
        var extra = [String]()
        if run.usedGuidance { extra.append("Personal guidance") }
        if run.usedProjectGuidance { extra.append("Project guidance") }
        if run.folderSearches > 0 { extra.append("Folder searches · \(run.folderSearches)") }
        if run.sharedScreen { extra.append("Screenshot") }
        other = extra
    }

    private static func display(_ label: String) -> String {
        let leaf = (label as NSString).lastPathComponent
        let invalid = CharacterSet.controlCharacters.union(.newlines)
        return String(String.UnicodeScalarView(leaf.unicodeScalars.filter { !invalid.contains($0) }.prefix(96)))
    }

    var counts: String {
        let count = provider == .claude ? excerptCount : apps.count
        let noun = provider == .claude ? "app excerpt" : "app"
        return "\(files.count) file\(files.count == 1 ? "" : "s") · \(count) \(noun)\(count == 1 ? "" : "s")"
    }

    var skill: String { skills.isEmpty ? "No skill" : skills.joined(separator:", ") }
    var summary: String { provider.rawValue + " · " + skill + " · " + counts }
    var details: [String] {
        [files.joined(separator:", "), apps.joined(separator:", "), other.joined(separator:" · ")].filter { !$0.isEmpty }
    }
    var description: String { ([summary] + details).joined(separator:"\n") }
}

final class ServiceSettings: ObservableObject {
    static let shared = ServiceSettings()
    @Published private(set) var provider = Provider.current
    @Published private(set) var available = Set<String>()
    @Published private(set) var approved = Set(UserDefaults.standard.stringArray(forKey:"PromptCastApprovedApps") ?? [])
    @Published private(set) var status = [Provider:String]()
    @Published private(set) var loading = false
    @Published var message = ""
    @Published private(set) var lastReceipt: RequestReceipt?
    @Published var useApps = UserDefaults.standard.bool(forKey:"PromptCastUseApps") {
        didSet { UserDefaults.standard.set(useApps,forKey:"PromptCastUseApps") }
    }
    @Published var claudeFolderPath = UserDefaults.standard.string(forKey:ClaudeScope.folderKey) ?? "" {
        didSet { UserDefaults.standard.set(claudeFolderPath,forKey:ClaudeScope.folderKey) }
    }
    @Published var claudeGuidance = UserDefaults.standard.bool(forKey:ClaudeScope.guidanceKey) {
        didSet { UserDefaults.standard.set(claudeGuidance,forKey:ClaudeScope.guidanceKey) }
    }
    @Published var claudeApps = ClaudeAppAccess(defaults:.standard) {
        didSet { claudeApps.save(to:.standard) }
    }
    @Published private(set) var installedClients = ClaudeApp.installed
    func claudeScope(for text: String, includeSlack: Bool) -> ClaudeScope? {
        guard provider == .claude else { return nil }
        var allowed = claudeApps.effective
        if !includeSlack { allowed.remove(.slack) }
        return ClaudeScope(folderPath:claudeFolderPath,personal:claudeGuidance,
                           links:ClaudeAppLink.inPrompt(text,allowed:allowed))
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
    // Only Codex uses the folder for skill discovery. Claude reviews files locally.
    var folder: URL? {
        let path = UserDefaults.standard.string(forKey:ContextOptions.folderKey) ?? ""
        return provider == .codex && !path.isEmpty ? URL(fileURLWithPath:path,isDirectory:true) : nil
    }

    func choose(_ value: Provider, refreshApps: Bool = true) {
        guard status[value] == "Signed in", value != provider else { return }
        UserDefaults.standard.set(value.rawValue,forKey:Provider.key)
        provider = value
        if value == .codex && refreshApps { refresh() }
        if lastReceipt?.provider != value { lastReceipt = nil }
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
    func refresh(accountsOnly: Bool = false, check: @escaping (Provider) -> String = ServiceSettings.accountStatus) {
        guard !loading else { return }
        if !accountsOnly { installedClients = ClaudeApp.installed }
        let discoverCodex = !accountsOnly && provider == .codex
        loading = true
        message = ""
        status = [:]
        for p in Provider.allCases {
            DispatchQueue.global(qos:.userInitiated).async {
                let state = check(p)
                RunLoop.main.perform(inModes:[.default,.modalPanel]) {
                    self.status[p] = state
                    if self.status.count == Provider.allCases.count {
                        self.finishRefresh(discoverCodex:discoverCodex)
                    }
                }
            }
        }
    }

    private func finishRefresh(discoverCodex: Bool) {
        guard discoverCodex, self.status[.codex] == "Signed in" else {
            if discoverCodex { self.available = [] }
            self.loading = false
            return
        }
        DispatchQueue.global(qos:.userInitiated).async {
            let result = try? ContextServer.discover(apps:true).services
            RunLoop.main.perform(inModes:[.default,.modalPanel]) {
                self.available = result ?? []
                self.loading = false
            }
        }
    }

    private static func accountStatus(_ provider: Provider) -> String {
        guard (try? provider.executable()) != nil else { return "CLI not found" }
        do { return try provider.signedIn() ? "Signed in" : "Sign in required" }
        catch { return "Couldn’t check sign-in" }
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
    @discardableResult func record(_ run: CodexRun) -> RequestReceipt {
        let receipt = RequestReceipt(run)
        lastReceipt = receipt
        return receipt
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
                Text("Sign in through the service’s CLI in Terminal. Claude requires Claude Code access. A Desktop login alone may be insufficient.")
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
                ClaudeAppSettings()
            }
            if !settings.message.isEmpty { Text(settings.message).foregroundStyle(Ink.coral).font(.caption) }
            if let receipt = settings.lastReceipt {
                Text(verbatim:"Last request · " + receipt.description).foregroundStyle(Ink.secondary).font(.caption)
            }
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

struct ClaudeAppSettings: View {
    @ObservedObject var settings = ServiceSettings.shared

    var body: some View {
        let clients = settings.installedClients
        let approved = settings.claudeApps.approved
        HStack {
            Toggle("Use approved apps",isOn:$settings.claudeApps.enabled)
                .toggleStyle(.switch).controlSize(.small).fixedSize()
            Spacer()
            Button("Select All") { settings.claudeApps.allow(clients,true,installed:clients) }
                .disabled(clients.isEmpty || (clients.isSubset(of:approved) && settings.claudeApps.enabled))
            Button("Deselect All") { settings.claudeApps.allow(approved,false,installed:clients) }
                .disabled(approved.isEmpty)
        }.font(.system(size:12)).buttonStyle(.plain)
        Text("Use each app’s command-line sign-in. These approvals are separate from Claude Desktop and Codex. Choose Fetch to read a link, then check the excerpt to share it.")
            .font(.caption).foregroundStyle(Ink.secondary)
        ForEach(ClaudeApp.allCases,id:\.self) { app in
            let installed = clients.contains(app)
            HStack {
                Toggle(app.name,isOn:Binding(get:{ approved.contains(app) },set:{
                    settings.claudeApps.allow([app],$0,installed:clients)
                })).toggleStyle(.checkbox).disabled(!installed && !approved.contains(app))
                Spacer()
                Text(installed ? app.command + " installed" : "Needs " + app.command)
                    .font(.caption).foregroundStyle(installed ? Ink.secondary : Ink.faint)
                Link("Setup",destination:app.setup).font(.caption).foregroundStyle(Ink.accent)
                    .accessibilityLabel("Open " + app.name + " CLI setup instructions")
            }
        }
        Text("Only linked issues, pull requests, Slack messages and Google Docs. Access is checked on Fetch. Switch off to pause without losing your choices.")
            .font(.caption).foregroundStyle(Ink.secondary)
    }
}
