import AppKit
import SwiftUI

// The preview never owns a host selection. Only an explicit live run can
// leave this window, and its input is always one of the bundled examples.
@MainActor final class GettingStarted: ObservableObject {
    static let completionKey = "PromptCastWelcomeComplete"
    static func shouldShow(trusted: Bool, value: (String) -> Any? = UserDefaults.standard.object(forKey:)) -> Bool {
        guard !trusted, value(completionKey) as? Bool != true else { return false }
        let established = [Provider.key, KeyCombo.preference, ContextOptions.folderKey,
                           ClaudeScope.folderKey, ClaudeScope.guidanceKey, ClaudeAppAccess.approvedKey,
                           ClaudeAppAccess.enabledKey, "PromptCastApprovedApps", "PromptCastUseApps"]
        return !established.contains { value($0) != nil }
    }

    enum Page { case example, providers, shortcuts, access }
    enum Example: String, CaseIterable {
        case brainstorm = "Brainstorm"
        case calculate = "Calculate"
        var question: String {
            switch self {
            case .brainstorm: return "Suggest three playful names for a bookshop café."
            case .calculate: return "Split a $90 dinner bill with a 20% tip between four people."
            }
        }
        var preview: String {
            switch self {
            case .brainstorm: return "The Reading Roast  ·  Chapter & Chai  ·  Brewed & Bound"
            case .calculate: return "$27 each, including the tip."
            }
        }
    }

    @Published private(set) var page: Page
    @Published private(set) var example: Example = .brainstorm
    @Published private(set) var live: Provider?
    @Published private(set) var answer: String?
    @Published private(set) var activity: WorkActivity?
    @Published private(set) var error = ""
    private var demoTask: Task<Void,Never>?
    private var job: CodexRun?
    private let delay: Duration
    let entry: Page

    init(page: Page = .example, delay: Duration = .milliseconds(1300)) {
        self.page = page
        self.entry = page
        self.delay = delay
    }

    var busy: Bool { activity != nil }
    var hasBack: Bool { page != entry }

    func navigate(_ page: Page) {
        guard !busy else { return }
        self.page = page
        error = ""
    }

    func back() {
        if busy { cancel(); return }
        navigate(page == .access ? .shortcuts : entry)
    }

    func select(_ example: Example) {
        guard !busy else { return }
        self.example = example
        answer = nil
        error = ""
    }

    func use(_ provider: Provider?) {
        guard !busy else { return }
        live = provider
        select(example)
        navigate(.example)
    }

    func cancel() {
        demoTask?.cancel()
        demoTask = nil
        job?.cancel()
        job = nil
        activity = nil
    }

    func run() {
        guard page == .example, !busy, answer == nil else { return }
        error = ""
        guard let live else {
            let typing = WorkActivity()
            typing.stage = .writing
            activity = typing
            let delay = self.delay
            demoTask = Task { [weak self] in
                do { try await Task.sleep(for:delay) } catch { return }
                guard let self, self.activity === typing else { return }
                self.answer = self.example.preview
                self.activity = nil
                self.demoTask = nil
            }
            return
        }

        let request = CodexRun(provider:live)
        job = request
        activity = request.activity
        request.start(.prompt(example.question),includeScreen:false,includeSlack:false,
                      options:ContextOptions(sampleOnly:true,provider:live)) { [weak self] response in
            guard let self, self.job === request else { return }
            self.job = nil
            self.activity = nil
            switch response {
            case .success(let text) where !text.trimmed.isEmpty:
                self.answer = text
                ServiceSettings.shared.record(request)
            default:
                self.error = "The example didn’t finish. Retry, check your sign-in or try the offline demo."
            }
        }
    }
}

struct GettingStartedView: View {
    @ObservedObject var guide: GettingStarted
    @ObservedObject var editor: Editor
    @ObservedObject var settings = ServiceSettings.shared
    var existingEditor = false
    let openEditor: () -> Void
    let dismiss: () -> Void
    let openAccessSettings: () -> Void
    @State private var waiting = false
    @State private var signingIn = false
    @State private var initialEvent: UUID?
    @Environment(\.accessibilityReduceMotion) private var reduce

    private func accounts() {
        guide.navigate(.providers)
        settings.refresh(accountsOnly:true)
    }

    private var editorTitle: String {
        if existingEditor || editor.result != nil || !editor.source.isEmpty { return "Return to editor" }
        if let provider = guide.live, guide.page != .providers { return "Open editor with " + provider.rawValue }
        return "Open editor"
    }

    var body: some View {
        VStack(spacing:0) {
            HStack {
                Spacer()
                if guide.page != .shortcuts && !(guide.page == .example && guide.live != nil && guide.answer != nil) {
                    Button(editorTitle,action:openEditor).buttonStyle(QuietButton()).disabled(guide.busy)
                }
            }
            .overlay {
                HStack(spacing:6) {
                    PromptCastMark().frame(width:24,height:24)
                    Text("PromptCast").font(.system(size:14,weight:.semibold))
                }
            }
            .padding(.horizontal,14).frame(height:48)
            Rule()
            VStack(alignment:.leading,spacing:14) {
                switch guide.page {
                case .example: example
                case .providers: providers
                case .shortcuts: shortcuts
                case .access: access
                }
            }.padding(.horizontal,26).padding(.vertical,21)
                .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
            Rule()
            HStack(spacing:10) {
                if guide.hasBack {
                    Button { guide.back() } label: { Label("Back",systemImage:"chevron.left") }
                        .buttonStyle(QuietButton())
                } else if guide.page == .example {
                    Button("Shortcuts…") { guide.navigate(.shortcuts) }
                        .buttonStyle(QuietButton()).disabled(guide.busy)
                }
                Spacer()
                actions
            }.padding(.horizontal,18).frame(height:60)
        }
        .frame(width:580,height:442).glass()
        .onExitCommand {
            if guide.busy || guide.hasBack { guide.back() } else { dismiss() }
        }
        .onAppear { initialEvent = editor.lastShortcut?.id }
        .onReceive(NotificationCenter.default.publisher(for:NSApplication.didBecomeActiveNotification)) { _ in
            guard signingIn, guide.page == .providers else { return }
            signingIn = false
            accounts()
        }
        .onReceive(Timer.publish(every:1,on:.main,in:.common).autoconnect()) { _ in
            if guide.page == .access || guide.page == .shortcuts {
                let trusted = AXIsProcessTrusted()
                if editor.trusted != trusted { editor.trusted = trusted }
            }
        }
    }

    private func heading(_ title: String, _ message: String) -> some View {
        VStack(alignment:.leading,spacing:6) {
            Text(title).font(.system(size:25,weight:.bold,design:.rounded))
            Text(message).font(.system(size:14)).foregroundStyle(Ink.secondary)
                .fixedSize(horizontal:false,vertical:true)
        }
    }

    @ViewBuilder private var example: some View {
        heading(guide.answer == nil ? "Ask right where you write" : "The answer takes its place",
                guide.answer == nil ? "Run the selected question to see its answer appear in the same spot." :
                    "In a supported app, select text and choose Services → Rewrite with PromptCast.")
        HStack(spacing:6) {
            ForEach(GettingStarted.Example.allCases,id:\.self) { item in
                Button(item.rawValue) { guide.select(item) }
                    .buttonStyle(.plain).padding(.horizontal,10).frame(height:26)
                    .foregroundStyle(guide.example == item ? Ink.accent : Ink.secondary)
                    .background(guide.example == item ? Ink.accent.opacity(0.16) : .clear,in:Capsule())
                    .accessibilityAddTraits(guide.example == item ? .isSelected : [])
                    .disabled(guide.busy)
            }
            Spacer()
            Label(guide.live?.rawValue ?? "Offline demo",systemImage:guide.live == nil ? "lock.fill" : "sparkles")
                .foregroundStyle(Ink.active)
        }.font(.system(size:12.5,weight:.medium))
        VStack(alignment:.leading,spacing:9) {
            HStack {
                Label(guide.answer == nil ? "Selected text" : guide.live == nil ? "Sample answer" : "Answer",
                      systemImage:guide.answer == nil ? "text.cursor" : "checkmark.circle")
                    .font(.system(size:12,weight:.medium)).foregroundStyle(Ink.secondary)
                Spacer()
                if guide.answer != nil {
                    Button("Reset") { guide.select(guide.example) }.buttonStyle(.plain).foregroundStyle(Ink.accent)
                }
            }
            ScrollView {
                Text(verbatim:guide.answer ?? guide.example.question)
                    .font(.system(size:16,weight:.medium)).lineSpacing(3)
                    .textSelection(.enabled).padding(5)
                    .background(guide.answer == nil ? Ink.accent.opacity(0.27) : .clear,in:RoundedRectangle(cornerRadius:4))
                    .frame(maxWidth:.infinity,alignment:.leading)
            }
        }
        .padding(14).frame(height:102)
        .background(.black.opacity(0.22),in:RoundedRectangle(cornerRadius:13))
        .overlay(RoundedRectangle(cornerRadius:13).strokeBorder(Ink.accent.opacity(0.26)))
        .animation(reduce ? nil : .easeInOut(duration:0.2),value:guide.answer)
        if let activity = guide.activity {
            WorkingPet(activity:activity,demo:guide.live == nil,stop:guide.cancel)
                .frame(maxWidth:.infinity).frame(height:46)
        } else {
            Text(exampleNote).foregroundStyle(guide.error.isEmpty ? Ink.secondary : Ink.coral)
                .font(.system(size:13)).fixedSize(horizontal:false,vertical:true)
        }
    }

    private var exampleNote: String {
        if !guide.error.isEmpty { return guide.error }
        guard let provider = guide.live else {
            return "This demo uses a built-in answer. Nothing leaves your Mac. No permissions needed."
        }
        return guide.answer == nil
            ? "\(provider.rawValue) will receive the sample question. No skills, files, connected apps or screenshots are attached. Your account usage applies."
            : "Only the sample was submitted. Review your context settings in the editor before sending your own text."
    }

    @ViewBuilder private var providers: some View {
        heading("Choose your AI", "PromptCast checks your local sign-in. You’ll see the question before anything is sent.")
        ForEach(Provider.allCases,id:\.self) { p in
            let status = settings.status[p]
            HStack(spacing:10) {
                Image(systemName:status == "Signed in" ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(status == "Signed in" ? Ink.active : Ink.faint)
                VStack(alignment:.leading,spacing:4) {
                    Text(p == .codex ? "Codex" : "Claude Code").fontWeight(.semibold)
                    Text(status == "CLI not found" ? "Not installed" : status ?? "Checking…")
                        .font(.system(size:12)).foregroundStyle(Ink.secondary)
                }
                Spacer()
                if status == "Signed in" {
                    Button("Use " + p.rawValue) { guide.use(p) }.buttonStyle(LaunchButton())
                } else if status == "Sign in required" {
                    Button("Sign in…") { signingIn = true; settings.signIn(p) }.buttonStyle(QuietButton())
                } else if status == "CLI not found" {
                    Link("Installation guide ↗",destination:p == .codex
                         ? URL(string:"https://developers.openai.com/codex/cli/")!
                         : URL(string:"https://code.claude.com/docs/en/quickstart")!)
                }
            }.padding(.horizontal,14).frame(height:60)
                .background(.white.opacity(0.055),in:RoundedRectangle(cornerRadius:12))
        }
        Text(settings.message.isEmpty ? "Sign-in opens Terminal. A desktop login alone may not connect the command-line app." : settings.message)
            .font(.system(size:13)).foregroundStyle(Ink.secondary)
    }

    @ViewBuilder private var shortcuts: some View {
        heading("Use PromptCast in other apps", "Choose what works for you. You can always paste a question into the editor.")
        VStack(alignment:.leading,spacing:7) {
            Label("Services · No Accessibility access needed",systemImage:"cursorarrow.click").foregroundStyle(Ink.active)
            Text("In supported apps, select text and right-click → Services → Rewrite with PromptCast.")
            Text("To set a keyboard shortcut, go to System Settings → Keyboard → Keyboard Shortcuts → Services. Pick a different combination from the one below.")
                .foregroundStyle(Ink.secondary)
        }.font(.system(size:13)).fixedSize(horizontal:false,vertical:true)
        Rule()
        HStack {
            Text("Global shortcut").fontWeight(.semibold)
            KeyHint(editor.shortcutLabel)
            Spacer()
            Button(editor.trusted ? "Check shortcut" : "How it works") { guide.navigate(.access) }
                .buttonStyle(QuietButton())
        }
        Text(editor.trusted ? "Selection access is available on this Mac." : "Optional. Uses Accessibility to read and replace selections in more apps.")
            .font(.system(size:13)).foregroundStyle(Ink.secondary)
    }

    @ViewBuilder private var access: some View {
        heading("Global shortcut", "Accessibility gives broad control of other apps. PromptCast uses it to read your selection and paste the answer when you invoke it.")
        HStack {
            Label(editor.trusted ? "Selection access available" : waiting ? "Waiting for access…" : "Selection access is off",
                  systemImage:editor.trusted ? "checkmark.circle.fill" : "info.circle")
                .foregroundStyle(editor.trusted ? Ink.active : Ink.secondary)
            Spacer()
            Button("Recheck",action:editor.recheck).buttonStyle(QuietButton())
        }
        if editor.trusted && editor.shortcutLabel == "Unavailable" {
            Text("This shortcut is in use or couldn’t be registered. Choose another combination below.")
        } else if editor.trusted {
            Text("Select a few words in TextEdit and press \(editor.shortcutLabel). Press Esc to close the picker without sending anything.")
            if let event = editor.lastShortcut, initialEvent != event.id {
                Text(event.summary).foregroundStyle(Ink.active)
            }
        } else {
            Text("In Privacy & Security, look for Accessibility or Device Control and Data Access. Enable only the copy you trust. This window checks automatically.")
            Button("Show this copy in Finder") { NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL]) }
                .buttonStyle(.link)
        }
        Text("The shortcut can change your clipboard. Screen recording is separate. If access is restricted, use Services or the editor.")
            .font(.system(size:13)).foregroundStyle(Ink.secondary)
    }

    @ViewBuilder private var actions: some View {
        switch guide.page {
        case .example:
            if guide.busy {
                Text("Esc to stop").foregroundStyle(Ink.secondary)
            } else if guide.answer == nil {
                Button(guide.live == nil ? "Use my AI…" : "Change AI…",action:accounts).buttonStyle(QuietButton())
                Button(action:guide.run) { CommandLabel(guide.live?.ask ?? "Run demo","↩") }
                    .buttonStyle(LaunchButton()).keyboardShortcut(.defaultAction)
            } else if guide.live == nil {
                Button("Use my AI…",action:accounts).buttonStyle(LaunchButton()).keyboardShortcut(.defaultAction)
            } else {
                Button(editorTitle,action:openEditor).buttonStyle(LaunchButton()).keyboardShortcut(.defaultAction)
            }
        case .providers:
            Button("Offline demo") { guide.use(nil) }.buttonStyle(QuietButton())
            Button("Refresh",action:accounts).buttonStyle(QuietButton()).disabled(settings.loading)
        case .shortcuts:
            Button(editorTitle,action:openEditor).buttonStyle(LaunchButton()).keyboardShortcut(.defaultAction)
        case .access:
            if editor.trusted {
                Button("Change shortcut",action:editor.changeShortcut).buttonStyle(QuietButton())
                Button("Done",action:dismiss).buttonStyle(LaunchButton())
            } else {
                Button("Maybe later",action:dismiss).buttonStyle(QuietButton())
                Button("Open System Settings…") { waiting = true; openAccessSettings() }
                    .buttonStyle(QuietButton())
            }
        }
    }
}
