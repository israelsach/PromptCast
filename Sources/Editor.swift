import SwiftUI
import AppKit

final class Editor: ObservableObject {
    @Published var skills = [Skill]()
    @Published var mode = "" {
        didSet { if oldValue != mode { skillChoice = nil } }
    }
    @Published var review: ClaudeReview?
    @Published var skillChoice: ClaudePrompt.Choice?
    var needsSkillChoice: Bool {
        ServiceSettings.shared.provider == .claude && mode == Transform.asPrompt &&
            skillChoice == nil && ClaudePrompt(source,skills:skills,catalogPending:phase == .loading) != nil
    }
    @Published var phase = SkillLoader.Phase.loading
    private let loader: SkillLoader
    var hasSkillContext: Bool { loader.hasContext }

    init(loader: SkillLoader = SkillLoader()) { self.loader = loader }

    func refreshSkills() {
        let wasPrompt = mode == Transform.asPrompt
        notice = ""
        loader.invalidate()
        reload()
        if !wasPrompt { mode = "" }
    }

    func reload() {
        review = nil
        let settings = ServiceSettings.shared
        phase = .loading
        skillChoice = nil
        mode = Transform.asPrompt
        skills = []
        loader.load(settings.provider,settings.folder) { [weak self] outcome in
            guard let self, self.loader.matches(settings.provider,settings.folder) else { return }
            switch outcome {
            case .failure: self.phase = .failed
            case .success(let skills):
                self.skills = skills
                if !self.busy, self.result == nil, self.notice.isEmpty { self.notice = self.loader.notice }
                self.phase = .ready
            }
        }
    }
    @Published var source = "" {
        didSet { if oldValue != source { skillChoice = nil; review = nil } }
    }
    @Published var result: String? {
        didSet {
            if result == nil { receipt = nil; reviewLinks = false }
            linkChanges = reviewLinks ? result.flatMap { Links.changes(from:source,to:$0,references:references) } : nil
        }
    }
    private var reviewLinks = false
    private(set) var linkChanges: Links.Changes?
    private(set) var receipt: RequestReceipt?
    @Published var notice = ""
    var showProgress: (Bool) -> Void = { _ in }
    @Published var busy = false {
        didSet { if busy != oldValue { showProgress(busy) } }
    }
    @Published var includeScreen = false
    @Published var includeSlack = true
    @Published var trusted = false
    @Published var revision = UUID()
    var target: Selection?
    var references = [Links.Link]()
    let recovery = ServiceRecovery()
    @Published var registration = "Shortcut not registered"
    @Published var lastShortcut: SelectionAttempt?
    @Published var lastMenu: SelectionAttempt?
    func recheck() { trusted = AXIsProcessTrusted() }
    @Published var shortcutLabel = ""
    var changeShortcut: () -> Void = {}
    var requestAccess: () -> Void = {}
    var dismiss: () -> Void = {}
    var replace: (Selection, String) -> Void = { _, _ in }
    private var job: CodexRun?
    var activity: WorkActivity? { job?.activity }

    var canRun: Bool {
        !busy && review == nil && result == nil && !source.trimmed.isEmpty && !mode.isEmpty && !needsSkillChoice
    }
    func start(_ selection: Selection?) {
        reset()
        reload()
        trusted = AXIsProcessTrusted()
        target = selection
        references = selection?.references ?? []
        source = selection?.input ?? ""
        revision = UUID()
    }
    func reset() {
        review = nil
        loader.cancel()
        cancel()
        source = ""
        includeSlack = true
        result = nil
        target = nil
        notice = ""
    }
    func clipboard() {
        var captured = [Links.Link]()
        guard let text = Links.read(.general,report:{ captured = $0 }) else {
            notice = "No text on the clipboard."
            return
        }
        source = text
        references = captured
        target = nil
        notice = ""
    }
    func cancel() {
        includeScreen = false
        job?.cancel()
        job = nil
        busy = false
    }
    @MainActor func run() {
        guard canRun else { return }
        guard loader.matches(ServiceSettings.shared.provider,ServiceSettings.shared.folder) else { reload(); return }
        let input: Transform
        do {
            input = try Transform.selection(source, mode: mode, skills: skills,
                                            provider:ServiceSettings.shared.provider,choice:skillChoice)
        } catch { notice = error.localizedDescription; return }
        if let scope = ServiceSettings.shared.claudeScope(for:source,includeSlack:includeSlack) {
            review = ClaudeReview(scope:scope,input:input)
            return
        }
        send(input,sources:[])
    }

    @MainActor func approve(_ sources: [ClaudeSource]) {
        guard let pending = review, !busy, pending.scope == ServiceSettings.shared.claudeScope(for:source,includeSlack:includeSlack) else {
            review = nil
            return
        }
        review = nil
        send(pending.input,sources:sources)
    }

    @MainActor private func send(_ input: Transform, sources: [ClaudeSource]) {
        let run = CodexRun()
        notice = ""
        job = run
        busy = true
        run.start(input, includeScreen: includeScreen, includeSlack: includeSlack, options: .selected(sources)) { [weak self] reply in
            guard let self, self.job === run else { return }
            self.job = nil
            self.busy = false
            self.includeScreen = false
            switch reply {
            case .success(let text):
                self.receipt = ServiceSettings.shared.record(run)
                self.reviewLinks = input.selectedSkill != nil
                self.result = text
                self.notice = run.contextNotice
            case .failure(let error):
                if input.selectedSkill != nil { self.loader.invalidate() }
                self.notice = error.localizedDescription
            }
        }
    }
    func copy() {
        guard let text = result, !text.trimmed.isEmpty else { return }
        if Links.write(text,to:.general,references:references) { dismiss() } else { notice = "Couldn’t copy. Select the result and press ⌘C." }
    }
}

private struct ReceiptView: View {
    let receipt: RequestReceipt
    @State private var expanded = false

    var body: some View {
        Button { expanded.toggle() } label: {
            HStack(spacing:6) {
                Image(systemName:"checkmark.circle").foregroundStyle(Ink.active)
                Text(verbatim:receipt.skill).lineLimit(1).truncationMode(.middle)
                Spacer(minLength:0)
                Text(verbatim:receipt.counts).fixedSize()
                Image(systemName:"info.circle").foregroundStyle(Ink.accent)
            }
            .font(.system(size:12,weight:.medium)).foregroundStyle(Ink.secondary)
            .padding(.horizontal,10).frame(height:30)
            .background(Ink.active.opacity(0.06),in:RoundedRectangle(cornerRadius:8))
        }
        .buttonStyle(.plain).padding(.horizontal,18).padding(.bottom,8)
        .accessibilityLabel("Shared with " + receipt.description)
        .help("See what was shared with " + receipt.provider.rawValue)
        .popover(isPresented:$expanded) {
            ScrollView {
                Text(verbatim:receipt.description).font(.system(size:13))
                    .frame(maxWidth:.infinity,alignment:.leading).padding(14)
            }.frame(width:320,height:150)
        }
    }
}

struct EditorView: View {
    @ObservedObject var editor: Editor
    let headerInset: CGFloat
    @ObservedObject var settings = ServiceSettings.shared
    @AppStorage(ContextOptions.folderKey) private var folderPath = ""
    @FocusState private var focus: Field?
    @State private var browsing = false
    @State private var showAccessHelp = false
    @State private var candidate = ""
    @State private var query = ""
    enum Field { case source, output }

    private var isPrompt: Bool { editor.mode == Transform.asPrompt }
    private var preview: Bool { editor.result != nil }
    private var buttonTitle: String {
        if settings.claudeScope(for:editor.source,includeSlack:editor.includeSlack) != nil { return "Review context" }
        if isPrompt && settings.provider == .claude && editor.phase == .failed && !editor.needsSkillChoice { return "Run without a skill" }
        if isPrompt { return settings.provider.ask }
        return editor.mode == "text-refinement" ? "Refine" : "Apply skill"
    }
    private var placeholder: String {
        if isPrompt { return "Ask a question or describe what to write…" }
        return editor.mode == "text-refinement" ? "Type or paste a draft to refine…" : "Type or paste text for this skill…"
    }
    private var output: Binding<String> {
        Binding(get: { editor.result ?? "" }, set: { editor.result = $0 })
    }

    var body: some View {
        VStack(spacing:0) {
            HStack {
                ProviderButton().disabled(editor.busy || preview || editor.review != nil)
                Spacer()
                ViewThatFits(in:.horizontal) {
                    Text("PromptCast").font(.system(size:13,weight:.semibold)).foregroundStyle(Ink.secondary).fixedSize()
                    Color.clear.frame(width:0,height:0)
                }
                Spacer()
                Button {
                    editor.recheck()
                    showAccessHelp = true
                } label: {
                    HStack(spacing:4) {
                        Image(systemName:"info.circle")
                    }.foregroundStyle(Ink.secondary)
                        .frame(minWidth:24,minHeight:28).contentShape(Rectangle())
                }.buttonStyle(.plain)
                    .accessibilityLabel("Selection diagnostics and last request")
                    .help("Check access, shortcut events and the last request")
                    .popover(isPresented:$showAccessHelp) {
                        SelectionStatusView(editor:editor) {
                            showAccessHelp = false
                            editor.requestAccess()
                        }
                    }
                Button(action:editor.trusted ? editor.changeShortcut : editor.requestAccess) {
                    HStack(spacing:7) {
                        Image(systemName:"keyboard")
                        if editor.trusted { KeyHint(editor.shortcutLabel) }
                        else { Text("Shortcuts") }
                    }
                }.buttonStyle(QuietButton())
                    .accessibilityLabel(editor.trusted ? "Change shortcut \(editor.shortcutLabel)" : "Shortcut options")
                    .help("Use Services or configure a global shortcut").disabled(editor.busy)
            }.padding(.leading,headerInset).padding(.trailing,14).frame(height:42)
            Rule()
            RecoveryBar(recovery:editor.recovery)
            if let review = editor.review {
                ClaudeReviewView(review:review,screen:editor.includeScreen,compact:false,
                                 back:{ editor.review = nil },approve:editor.approve)
            } else if browsing {
                browser
            } else {
                heading
                if preview, let receipt = editor.receipt {
                    ReceiptView(receipt:receipt)
                }
                if editor.phase != .ready && !preview { SkillStatus(phase:editor.phase,retry:editor.reload) }
                field
                if !preview {
                    ContextControls(screen:$editor.includeScreen,slack:$editor.includeSlack,
                                    choice:$editor.skillChoice, text:editor.source,mode:editor.mode,
                                    skills:editor.skills,phase:editor.phase).disabled(editor.busy)
                }
                if let changes = editor.linkChanges { LinkDisclosure(changes:changes) }
                if !editor.notice.isEmpty {
                    AlertLine(text:editor.notice)
                }
                footer
            }
        }
        .frame(minWidth:516,minHeight:365).glass()
        .onChange(of:settings.provider) {
            // An unseen editor must not start personal discovery during onboarding.
            guard editor.hasSkillContext else { return }
            editor.includeScreen = false
            editor.includeSlack = true
            editor.notice = ""
            editor.reload()
            browsing = false
        }
        .onChange(of:settings.claudeScope(for:editor.source,includeSlack:editor.includeSlack)) { editor.review = nil }
        .onChange(of:folderPath) {
            guard editor.hasSkillContext else { return }
            editor.reload()
            browsing = false
        }
        .onChange(of:editor.revision) { browsing = false; focus = .source }
        .onChange(of:browsing) { if !browsing { focus = .source } }
        .onChange(of:preview) { focus = preview ? .output : .source }
        .onAppear { focus = .source }
        .onReceive(Timer.publish(every:2,on:.main,in:.common).autoconnect()) { _ in
            guard NSApp.windows.contains(where: { $0.isVisible && $0.title == "PromptCast" }) else { return }
            let trusted = AXIsProcessTrusted()
            if editor.trusted != trusted { editor.trusted = trusted }
        }
    }

    private func selectAction() {
        editor.mode = candidate
        browsing = false
    }
    private func back() {
        if query.isEmpty { browsing = false } else { query = "" }
    }
    @ViewBuilder private var browser: some View {
        let rows = Commands.matches(editor.skills,query)
        CommandList(mode:$candidate,query:$query,rows:rows,skills:editor.skills,commit:selectAction,cancel:back,phase:editor.phase) {
            if candidate != Transform.asPrompt { candidate = "" }
            editor.refreshSkills()
        }
            .padding(.bottom,12)
        ActionBar(busy:false,label:"Choose action") {
            Button(action:back) { CommandLabel(query.isEmpty ? "Back" : "Clear","esc") }
                .buttonStyle(QuietButton()).keyboardShortcut(.cancelAction)
            Button(action:selectAction) { CommandLabel("Choose","↩") }
                .buttonStyle(LaunchButton()).keyboardShortcut(.defaultAction).disabled(!rows.contains(candidate))
        }
    }

    private var heading: some View {
        HStack {
            Button {
                candidate = editor.mode
                query = ""
                browsing = true
            } label: {
                HStack(spacing:10) {
                    ActionIcon(id:editor.mode)
                    Text(preview ? "Result" : editor.mode.isEmpty ? "Choose action" : Commands.title(editor.mode))
                        .font(.system(size:18,weight:.semibold)).lineLimit(1)
                    if preview {
                        Text(Commands.title(editor.mode)).foregroundStyle(Ink.secondary).lineLimit(1)
                    } else {
                        Image(systemName:"chevron.down").font(.system(size:12,weight:.semibold)).foregroundStyle(Ink.secondary)
                    }
                }.contentShape(Rectangle())
            }.buttonStyle(.plain).disabled(preview || editor.busy)
                .help(preview ? "Result" : "Choose an action")
            Spacer()
            if !preview && editor.skills.contains(where: { $0.id == "text-refinement" }) {
                Button {
                    editor.mode = isPrompt ? "text-refinement" : Transform.asPrompt
                    focus = .source
                } label: {
                    CommandLabel(isPrompt ? "Text Refinement" : settings.provider.ask,"⌘ K")
                }.buttonStyle(QuietButton()).keyboardShortcut("k").disabled(editor.busy)
            }
        }.padding(.leading,21).padding(.trailing,13).frame(height:49)
    }

    private var field: some View {
        VStack(spacing:0) {
            ZStack(alignment:.topLeading) {
                if preview {
                    TextEditor(text:output).focused($focus,equals:.output).accessibilityLabel("Result")
                } else {
                    if editor.source.isEmpty {
                        VStack(alignment:.leading,spacing:6) {
                            Text(placeholder).foregroundStyle(Ink.faint)
                            if !editor.trusted {
                                Text("Or right-click selected text → Services → Rewrite with PromptCast")
                                    .font(.system(size:12)).foregroundStyle(Ink.secondary)
                            }
                        }.padding(.horizontal,5).allowsHitTesting(false)
                    }
                    TextEditor(text:$editor.source).focused($focus,equals:.source)
                        .disabled(editor.busy).accessibilityLabel(isPrompt ? "Prompt" : "Input")
                }
            }
            .scrollContentBackground(.hidden).font(.system(size:16)).lineSpacing(4)
            .frame(maxWidth:.infinity,minHeight:80,maxHeight:.infinity,alignment:.topLeading)
            .padding(.horizontal,12).padding(.top,16)
            .background(alignment:.bottom) {
                if !preview && editor.source.isEmpty {
                    Signal().frame(height:54).opacity(0.55)
                }
            }
            HStack {
                if let name = editor.target?.app.localizedName, !preview {
                    Text("From \(name)")
                } else if editor.source.isEmpty && !preview {
                    if editor.trusted && editor.shortcutLabel != "Unavailable" {
                        Text("Select text in any app and press \(editor.shortcutLabel)")
                    } else {
                        Text("Type here or paste a question")
                    }
                } else {
                    let count = (editor.result ?? editor.source).count
                    Text(count == 1 ? "1 character" : "\(count) characters")
                }
                Spacer()
                if !preview {
                    Button { editor.clipboard() } label: {
                        CommandLabel("Use clipboard","⇧ ⌘ V")
                    }.buttonStyle(QuietButton()).keyboardShortcut("v",modifiers:[.command,.shift]).disabled(editor.busy)
                }
            }.font(.system(size:12)).foregroundStyle(Ink.faint).padding(.leading,16).padding(.trailing,6).frame(height:35)
        }
        .background(.black.opacity(0.19)).clipShape(RoundedRectangle(cornerRadius:13))
        .overlay(RoundedRectangle(cornerRadius:13).strokeBorder(focus == nil ? Ink.line : Ink.accent.opacity(0.39)).allowsHitTesting(false))
        .padding(.horizontal,18).padding(.bottom,preview ? 17 : 0)
    }

    private var footer: some View {
        ActionBar(busy:editor.busy, label:preview ? "Editable" : "Preview first") {
            if editor.busy {
                Button(action:editor.cancel) { CommandLabel("Stop","esc") }.buttonStyle(QuietButton()).keyboardShortcut(.cancelAction)
            } else if preview {
                Button { editor.result = nil; editor.notice = "" } label: { CommandLabel("Back","esc") }
                    .buttonStyle(QuietButton()).keyboardShortcut(.cancelAction)
                Group {
                    if let target = editor.target {
                        Button(action:editor.copy) { CommandLabel("Copy","⇧ ⌘ C") }
                            .buttonStyle(QuietButton()).keyboardShortcut("c",modifiers:[.shift,.command])
                        if editor.linkChanges != nil {
                            Button("Replace anyway") { editor.replace(target,editor.result ?? "") }.buttonStyle(QuietButton())
                        } else {
                            Button { editor.replace(target,editor.result ?? "") } label: { CommandLabel("Replace","⌘ ↩") }
                                .buttonStyle(LaunchButton()).keyboardShortcut(.return,modifiers:.command)
                        }
                    } else {
                        Button(action:editor.copy) { CommandLabel("Copy","⌘ ↩") }
                            .buttonStyle(LaunchButton()).keyboardShortcut(.return,modifiers:.command)
                    }
                }.disabled((editor.result ?? "").trimmed.isEmpty)
            } else {
                Button(action:editor.dismiss) { CommandLabel("Cancel","esc") }.buttonStyle(QuietButton()).keyboardShortcut(.cancelAction)
                Button(action:editor.run) { CommandLabel(buttonTitle,"⌘ ↩") }
                    .buttonStyle(LaunchButton()).keyboardShortcut(.return,modifiers:.command).disabled(!editor.canRun)
            }
        }
    }
}
