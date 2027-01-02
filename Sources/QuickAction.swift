import SwiftUI
import AppKit

// A slow accessibility or Copy response must not look like a missed shortcut.
// This panel never takes the source field's keyboard or mouse focus.
final class CaptureStatus: NSPanel {
    init() {
        super.init(contentRect:NSRect(x:0,y:0,width:174,height:34),
                   styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        isOpaque = false
        backgroundColor = .clear
        ignoresMouseEvents = true
        hidesOnDeactivate = false
        animationBehavior = .none
        collectionBehavior = [.moveToActiveSpace,.fullScreenAuxiliary]
        level = .floating
        let label = NSTextField(labelWithString:"Reading selection…")
        label.font = .systemFont(ofSize:13,weight:.medium)
        label.textColor = .white
        label.alignment = .center
        label.frame = NSRect(x:0,y:9,width:174,height:17)
        contentView?.wantsLayer = true
        contentView?.layer?.backgroundColor = NSColor(white:0.13,alpha:0.97).cgColor
        contentView?.layer?.cornerRadius = 12
        contentView?.addSubview(label)
    }

    func show(at point: CGPoint) {
        guard let screen = NSScreen.screens.first(where:{ $0.frame.contains(point) }) ?? NSScreen.main else { return }
        let placement = Placement(anchor:CGRect(origin:point,size:.zero),visible:screen.visibleFrame)
        setFrameOrigin(placement.origin(for:frame.size,gap:32))
        orderFrontRegardless()
        displayIfNeeded()
    }
}

// This window can take keyboard focus without activating PromptCast and moving the
// insertion point away from the source app.
private final class ActionPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

final class QuickAction: NSObject, ObservableObject, NSWindowDelegate {
    let text: String
    let origin: Selection?
    let references: [Links.Link]
    @Published var needsReview = false
    @Published private(set) var linkChanges: Links.Changes?
    @Published var skills: [Skill]
    @Published var mode = "" {
        didSet {
            if oldValue != mode {
                skillChoice = nil
                if missingRefinement { missingRefinement = false; warning = "" }
            }
        }
    }
    @Published var review: ClaudeReview?
    @Published var skillChoice: ClaudePrompt.Choice?
    var needsSkillChoice: Bool {
        ServiceSettings.shared.provider == .claude && mode == Transform.asPrompt &&
            skillChoice == nil && ClaudePrompt(text,skills:skills,catalogPending:phase == .loading) != nil
    }
    @Published var phase = SkillLoader.Phase.loading
    private let loader: SkillLoader
    private(set) var activity = WorkActivity()
    @Published var busy = false {
        didSet {
            guard let panel, oldValue != busy else { return }
            panel.hasShadow = !busy
            reposition()
        }
    }
    @Published var warning = ""
    @Published private(set) var missingRefinement = false
    @Published var failedResult: String?
    @Published var includeScreen = false
    @Published var includeSlack = true
    private var job: CodexRun?
    private var insertion: Task<Void, Never>?
    private let placement: Placement?
    var compactProgress: Bool { placement?.petFrame.size == Placement.chipSize }
    private var panel: NSPanel!
    private var serviceReply: String?
    var onFinish: () -> Void = {}

    init(text: String, origin: Selection?, references: [Links.Link] = [], loader: SkillLoader = SkillLoader(), placement: Placement? = nil) {
        self.text = text
        self.origin = origin
        self.references = origin?.references ?? references
        // Save the trigger before discovery or interacting with the picker moves the pointer.
        self.placement = placement ?? Placement.near(origin)
        self.loader = loader
        skills = []
        super.init()
    }

    func reload() { loadActions(refineImmediately:false) }

    func refreshSkills() {
        let wasPrompt = mode == Transform.asPrompt
        loader.invalidate()
        reload()
        if !wasPrompt { mode = "" }
    }

    private func loadActions(refineImmediately: Bool) {
        review = nil
        skillChoice = nil
        let settings = ServiceSettings.shared
        skills = []
        phase = .loading
        // Keep Ask stable as rows arrive. The dedicated Refine service must
        // never turn an unavailable writing skill into a prompt request.
        missingRefinement = false
        mode = refineImmediately ? "" : Transform.asPrompt
        warning = ""
        loader.load(settings.provider,settings.folder,requiring:refineImmediately ? "text-refinement" : nil) { [weak self] outcome in
            guard let self, self.panel != nil,
                  self.loader.matches(settings.provider,settings.folder) else { return }
            switch outcome {
            case .failure:
                self.phase = .failed
            case .success(let skills):
                self.skills = skills
                if !self.busy, self.failedResult == nil, self.warning.isEmpty { self.warning = self.loader.notice }
                self.phase = .ready
                if refineImmediately, self.mode.isEmpty, !self.busy {
                    guard skills.contains(where:{ $0.id == "text-refinement" }) else {
                        self.missingRefinement = true
                        self.warning = "Refine requires an enabled text-refinement skill in " + settings.provider.rawValue + "."
                        return
                    }
                    self.mode = "text-refinement"
                    // A cache hit can arrive before show() has attached the panel's content.
                    RunLoop.main.perform(inModes:[.default,.modalPanel]) { [weak self] in
                        guard let self, self.mode == "text-refinement" else { return }
                        MainActor.assumeIsolated { self.submit() }
                    }
                }
            }
        }
    }

    func show(refineImmediately: Bool = false) {
        guard panel == nil else { raise(); return }
        var mask: NSWindow.StyleMask = .borderless
        if origin != nil { mask.insert(.nonactivatingPanel) }
        panel = ActionPanel(contentRect: .zero, styleMask: mask, backing: .buffered, defer: false)
        panel.stylePromptCastWindow()
        panel.animationBehavior = .none
        panel.title = "PromptCast Selection"
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        panel.level = .floating
        panel.delegate = self
        loadActions(refineImmediately:refineImmediately)
        let content = NSHostingView(rootView: QuickView(action: self))
        content.sizingOptions = [.minSize, .maxSize, .intrinsicContentSize]
        panel.contentView = content
        panel.setContentSize(content.fittingSize)
        reposition()
        if origin == nil { NSApp.activate() }
        raise()
    }

    private func reposition() {
        guard let panel, let placement else { return }
        // Wait for the hosting view to finish shrinking before moving the pet.
        if busy && panel.frame.size != placement.petFrame.size { return }
        let point = busy ? placement.petFrame.origin : placement.origin(for:panel.frame.size)
        if panel.frame.origin != point { panel.setFrameOrigin(point) }
    }

    func windowDidResize(_ notification: Notification) { reposition() }

    func raise() { if !busy { panel?.makeKeyAndOrderFront(nil) } }

    @MainActor func runService(refineImmediately: Bool) -> String? {
        show(refineImmediately:refineImmediately)
        let expiry = Timer(timeInterval: 165, target: self, selector: #selector(expireService(_:)), userInfo: nil, repeats: false)
        RunLoop.main.add(expiry, forMode: .modalPanel)
        defer { expiry.invalidate() }
        NSApp.runModal(for: panel)
        return serviceReply
    }

    @objc private func expireService(_ timer: Timer) { finish() }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        finish()
        return false
    }

    func finish() {
        guard panel != nil else { return }
        review = nil
        loader.cancel()
        insertion?.cancel()
        insertion = nil
        job?.cancel()
        job = nil
        includeScreen = false
        if origin == nil && NSApp.modalWindow === panel { NSApp.stopModal() }
        panel.orderOut(nil)
        panel.contentView = nil
        panel = nil
        onFinish()
    }

    @MainActor func submit() {
        guard panel != nil, review == nil, failedResult == nil, !busy, !mode.isEmpty, !needsSkillChoice else { return }
        let settings = ServiceSettings.shared
        guard loader.matches(settings.provider,settings.folder) else { reload(); return }
        let request: Transform
        do {
            request = try Transform.selection(text, mode: mode, skills: skills,
                                              provider:settings.provider,choice:skillChoice)
        } catch { warning = error.localizedDescription; return }
        if let scope = ServiceSettings.shared.claudeScope(for:text,includeSlack:includeSlack) {
            review = ClaudeReview(scope:scope,input:request)
            return
        }
        send(request,sources:[])
    }

    @MainActor func approve(_ sources: [ClaudeSource]) {
        guard let pending = review, !busy, pending.scope == ServiceSettings.shared.claudeScope(for:text,includeSlack:includeSlack) else {
            review = nil
            return
        }
        review = nil
        send(pending.input,sources:sources)
    }

    @MainActor private func send(_ request: Transform, sources: [ClaudeSource]) {
        warning = ""
        let current = CodexRun()
        job = current
        activity = current.activity
        busy = true
        current.start(request, includeScreen: includeScreen, includeSlack: includeSlack, options: .selected(sources)) { [weak self] answer in
            guard let self, self.job === current else { return }
            self.job = nil
            self.busy = false
            self.includeScreen = false
            switch answer {
            case .success(let result):
                ServiceSettings.shared.record(current)
                self.receive(result,request:request,notice:current.contextNotice)
            case .failure(let error):
                if request.selectedSkill != nil { self.loader.invalidate() }
                self.warning = error.localizedDescription
            }
        }
    }

    func receive(_ result: String, request: Transform, notice: String) {
        let review = Links.inspection(request,result:result,notice:notice,references:references)
        guard review.warning.isEmpty else {
            warning = review.warning
            linkChanges = review.changes
            needsReview = true
            failedResult = result
            return
        }
        apply(result)
    }

    func copyResult(_ text: String) -> Bool {
        Links.write(text,to:.general,references:references)
    }

    func apply(_ result: String) {
        needsReview = false
        linkChanges = nil
        guard let origin else {
            serviceReply = result
            finish()
            return
        }
        guard !busy else { return }
        panel.orderOut(nil)
        busy = true
        insertion = Task { @MainActor [weak self] in
            let outcome = await origin.replace(with: result)
            guard let self, !Task.isCancelled, self.panel != nil else { return }
            self.insertion = nil
            self.busy = false
            if outcome.shouldDismiss(result:result,copy:self.copyResult) {
                self.finish()
                return
            }
            self.failedResult = outcome == .identical ? nil : result
            self.warning = outcome.message
            self.raise()
        }
    }
}

private struct QuickView: View {
    @ObservedObject var action: QuickAction
    @ObservedObject var settings = ServiceSettings.shared
    @AppStorage(ContextOptions.folderKey) private var folderPath = ""
    @State private var query = ""

    private var submitTitle: String {
        if settings.claudeScope(for:action.text,includeSlack:action.includeSlack) != nil { return "Review context" }
        if settings.provider == .claude && action.phase == .failed && action.mode == Transform.asPrompt && !action.needsSkillChoice {
            return "Run without a skill"
        }
        return "Run & Replace"
    }

    private func cancel() {
        if action.busy || action.failedResult != nil || query.isEmpty { action.finish() }
        else { query = "" }
    }

    var body: some View {
        if action.busy {
            WorkingPet(activity:action.activity, compact:action.compactProgress, stop:action.finish)
        } else if let review = action.review {
            ClaudeReviewView(review:review,screen:action.includeScreen,compact:true,
                             back:{ action.review = nil },approve:action.approve)
                .frame(width:516).fixedSize(horizontal:false,vertical:true).glass()
                .onChange(of:settings.claudeScope(for:action.text,includeSlack:action.includeSlack)) {
                    action.review = nil
                    action.includeScreen = false
                    action.reload()
                }
        } else {
            picker
                .onChange(of:settings.provider) {
                    action.includeScreen = false
                    action.includeSlack = true
                    action.reload()
                    query = ""
                }
                .onChange(of:folderPath) {
                    action.reload()
                    query = ""
                }
        }
    }

    @ViewBuilder private var picker: some View {
        let rows = Commands.matches(action.skills,query)
        VStack(spacing:0) {
            if let result = action.failedResult {
                ScrollView {
                    Text(verbatim:result).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)
                }.frame(height:135).padding(20)
            } else {
                CommandList(mode:$action.mode,query:$query,rows:rows,skills:action.skills,source:action.origin?.app,
                            selection:action.text,commit:action.submit,cancel:cancel,phase:action.phase,refresh:action.refreshSkills)
                ContextControls(screen:$action.includeScreen,slack:$action.includeSlack,
                                choice:$action.skillChoice, text:action.text,mode:action.mode,
                                skills:action.skills,phase:action.phase)
            }
            if let changes = action.linkChanges { LinkDisclosure(changes:changes) }
            else if !action.warning.isEmpty { AlertLine(text:action.warning) }
            if action.missingRefinement {
                HStack {
                    if !action.skills.isEmpty {
                        Menu("Choose another skill") {
                            ForEach(action.skills) { skill in
                                Button(Commands.title(skill.id)) { query = ""; action.mode = skill.id }
                            }
                        }.fixedSize()
                    }
                    Spacer()
                    Button(settings.provider.ask + " instead") {
                        query = ""
                        action.mode = Transform.asPrompt
                    }.buttonStyle(QuietButton()).help("Select Ask without submitting your text.")
                }.font(.system(size:12)).padding(.horizontal,16).padding(.bottom,8)
            }
            ActionBar(busy:false) {
                if action.needsReview {
                    Button(action:cancel) { CommandLabel("Cancel","esc") }
                        .buttonStyle(LaunchButton()).keyboardShortcut(.cancelAction)
                } else {
                    Button(action:cancel) { CommandLabel(query.isEmpty || action.failedResult != nil ? "Cancel" : "Clear","esc") }
                        .buttonStyle(QuietButton()).keyboardShortcut(.cancelAction)
                }
                if let result = action.failedResult {
                    Button("Copy result") { if action.copyResult(result) { action.finish() } }.buttonStyle(QuietButton())
                    Button(action.needsReview ? "Replace anyway" : "Retry replacement") { action.apply(result) }.buttonStyle(QuietButton())
                } else {
                    Button(action:action.submit) { CommandLabel(submitTitle,"↩") }
                        .keyboardShortcut(.defaultAction).buttonStyle(LaunchButton())
                        .disabled(!rows.contains(action.mode) || action.needsSkillChoice)
                        .help(settings.claudeScope(for:action.text,includeSlack:action.includeSlack) != nil ? "Review files and linked app sources before sending anything to Claude." : "Replace the selection with the result from \(settings.provider.rawValue). Your message stays unsent.")
                }
            }
        }
        .frame(width:516).fixedSize(horizontal:false,vertical:true).glass()
    }
}
