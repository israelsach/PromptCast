import SwiftUI
import AppKit

// This window can take keyboard focus without activating PromptCast and moving the
// insertion point away from the source app.
private final class ActionPanel: NSPanel {
    override var canBecomeKey: Bool { true }
}

final class QuickAction: NSObject, ObservableObject, NSWindowDelegate {
    let text: String
    let origin: Selection?
    @Published var skills: [Skill]
    @Published var mode = Transform.asPrompt
    private(set) var activity = WorkActivity()
    @Published var busy = false {
        didSet { panel?.hasShadow = !busy }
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

    init(text: String, origin: Selection?) {
        self.text = text
        self.origin = origin
        // Save the trigger before discovery or interacting with the picker moves the pointer.
        placement = Placement.near(origin)
        skills = Skill.discover(provider:Provider.current, folder:ServiceSettings.shared.folder)
        super.init()
        mode = skills.contains(where: { $0.id == "text-refinement" }) ? "text-refinement" : Transform.asPrompt
    }

    func show() {
        var mask: NSWindow.StyleMask = .borderless
        if origin != nil { mask.insert(.nonactivatingPanel) }
        panel = ActionPanel(contentRect: .zero, styleMask: mask, backing: .buffered, defer: false)
        panel.stylePromptCastWindow()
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
    }

    private func reposition() {
        guard let panel, let placement else { return }
        let point = busy ? placement.petOrigin() : placement.origin(for:panel.frame.size)
        if panel.frame.origin != point { panel.setFrameOrigin(point) }
    }

    func windowDidResize(_ notification: Notification) { reposition() }

    func raise() { panel?.makeKeyAndOrderFront(nil) }

    @MainActor func runService(refineImmediately: Bool) -> String? {
        show()
        if refineImmediately {
            mode = "text-refinement"
            submit()
        }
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
        guard !busy else { return }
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
            case .success(let result): ServiceSettings.shared.record(current); self.apply(result)
            case .failure(let error): self.warning = error.localizedDescription
            }
        }
    }

    func apply(_ result: String) {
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
            if outcome.shouldDismiss(result: result, copy: copyText) {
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
                    action.skills = Skill.discover(provider:settings.provider,folder:settings.folder)
                    action.mode = Transform.asPrompt
                    query = ""
                }
                .onChange(of:folderPath) {
                    action.skills = Skill.discover(provider:settings.provider,folder:settings.folder)
                    if !action.skills.contains(where:{ $0.id == action.mode }) { action.mode = Transform.asPrompt }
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
                            selection:action.text,commit:action.submit,cancel:cancel)
                ContextControls(screen:$action.includeScreen,slack:$action.includeSlack,
                                text:action.text,mode:action.mode)
            }
            if !action.warning.isEmpty { AlertLine(text:action.warning) }
            ActionBar(busy:false) {
                Button(action:cancel) {
                    CommandLabel(query.isEmpty || action.failedResult != nil ? "Cancel" : "Clear","esc")
                }.buttonStyle(QuietButton()).keyboardShortcut(.cancelAction)
                if let result = action.failedResult {
                    Button("Copy result") { if copyText(result) { action.finish() } }.buttonStyle(QuietButton())
                    Button("Retry replacement") { action.apply(result) }.buttonStyle(LaunchButton())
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
