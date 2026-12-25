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
    @Published var skills: [Skill]
    @Published var mode = ""
    @Published var phase = SkillLoader.Phase.loading
    private let loader: SkillLoader
    private var immediate = false
    private(set) var activity = WorkActivity()
    @Published var busy = false {
        didSet {
            guard let panel, oldValue != busy else { return }
            panel.hasShadow = !busy
            reposition()
        }
    }
    @Published var warning = ""
    @Published var failedResult: String?
    @Published var includeScreen = false
    @Published var includeSlack = true
    private var job: CodexRun?
    private var insertion: Task<Void, Never>?
    private var placement: Placement?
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

    func reload() {
        immediate = false
        let settings = ServiceSettings.shared
        skills = []
        phase = .loading
        mode = ""
        warning = ""
        loader.load(settings.provider,settings.folder) { [weak self] outcome in
            guard let self, self.panel != nil,
                  self.loader.matches(settings.provider,settings.folder) else { return }
            switch outcome {
            case .failure:
                self.phase = .failed
            case .success(let skills):
                self.skills = skills
                let automatic = self.immediate && self.mode.isEmpty
                self.immediate = false
                self.mode = SkillLoader.initialMode(skills,choice:self.mode)
                self.phase = .ready
                if automatic, !self.busy {
                    guard self.mode == "text-refinement" else {
                        self.mode = ""
                        self.warning = "Text Refinement is missing. Choose an action or cancel."
                        return
                    }
                    MainActor.assumeIsolated { self.submit() }
                }
            }
        }
    }

    func show() {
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
        let content = NSHostingView(rootView: QuickView(action: self))
        content.sizingOptions = [.minSize, .maxSize, .intrinsicContentSize]
        panel.contentView = content
        panel.setContentSize(content.fittingSize)
        reposition()
        if origin == nil { NSApp.activate() }
        raise()
        reload()
    }

    private func reposition() {
        guard let panel, let placement else { return }
        // Wait for the hosting view to finish shrinking before moving the pet.
        if busy && panel.frame.size != Placement.petSize { return }
        let point = busy ? placement.petOrigin() : placement.origin(for:panel.frame.size)
        if panel.frame.origin != point { panel.setFrameOrigin(point) }
    }

    func windowDidResize(_ notification: Notification) { reposition() }

    func raise() { if !busy { panel?.makeKeyAndOrderFront(nil) } }

    @MainActor func runService(refineImmediately: Bool) -> String? {
        show()
        immediate = refineImmediately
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
        guard !busy, !mode.isEmpty else { return }
        let settings = ServiceSettings.shared
        guard loader.matches(settings.provider,settings.folder) else { reload(); return }
        immediate = false
        let request: Transform
        do {
            request = try Transform.selection(text, mode: mode, skills: skills)
        } catch { warning = error.localizedDescription; return }
        warning = ""
        let current = CodexRun()
        job = current
        activity = current.activity
        busy = true
        current.start(request, includeScreen: includeScreen, includeSlack: includeSlack, options: .selected()) { [weak self] answer in
            guard let self, self.job === current else { return }
            self.job = nil
            self.busy = false
            self.includeScreen = false
            switch answer {
            case .success(let result):
                ServiceSettings.shared.record(current)
                self.receive(result,request:request,notice:current.contextNotice)
            case .failure(let error): self.warning = error.localizedDescription
            }
        }
    }

    func receive(_ result: String, request: Transform, notice: String) {
        let review = Links.review(request,result:result,notice:notice)
        guard review.isEmpty else {
            warning = review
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

    private func cancel() {
        if action.busy || action.failedResult != nil || query.isEmpty { action.finish() }
        else { query = "" }
    }

    var body: some View {
        if action.busy {
            WorkingPet(activity:action.activity, stop:action.finish)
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
                            selection:action.text,commit:action.submit,cancel:cancel,phase:action.phase,retry:action.reload)
                ContextControls(screen:$action.includeScreen,slack:$action.includeSlack,
                                text:action.text,mode:action.mode)
            }
            if !action.warning.isEmpty { AlertLine(text:action.warning) }
            ActionBar(busy:false) {
                Button(action:cancel) {
                    CommandLabel(query.isEmpty || action.failedResult != nil ? "Cancel" : "Clear","esc")
                }.buttonStyle(QuietButton()).keyboardShortcut(.cancelAction)
                if let result = action.failedResult {
                    Button("Copy result") { if action.copyResult(result) { action.finish() } }.buttonStyle(QuietButton())
                    Button(action.needsReview ? "Replace anyway" : "Retry replacement") { action.apply(result) }.buttonStyle(LaunchButton())
                } else {
                    Button(action:action.submit) { CommandLabel("Run & Replace","↩") }
                        .keyboardShortcut(.defaultAction).buttonStyle(LaunchButton())
                        .disabled(!rows.contains(action.mode))
                        .help("Replace the selection with the result from \(settings.provider.rawValue). Your message stays unsent.")
                }
            }
        }
        .frame(width:516).fixedSize(horizontal:false,vertical:true).glass()
    }
}
