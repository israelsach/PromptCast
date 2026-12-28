import AppKit
import SwiftUI

// The editor temporarily drops its native title bar while showing the transparent pet.
private final class EditorWindow: NSWindow {
    override var canBecomeKey: Bool { true }
}

@MainActor final class PromptCast: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    private let editor = Editor()
    private var status: NSStatusItem!
    private var window: NSWindow!
    private var shortcut: Shortcut?
    private var settingsPanel: NSPanel?
    private var welcomePanel: NSPanel?
    private var guide: GettingStarted?
    private var welcomePending = false
    private var showOnLaunch = true
    private var origin: NSRunningApplication?
    private var inserting = false
    private var capturing = false
    private let captureStatus = CaptureStatus()
    private var quick: QuickAction?
    private var savedEditor: (view: NSView, frame: NSRect, style: NSWindow.StyleMask)?
    private var editorAnchor: Placement?

    @MainActor func applicationDidFinishLaunching(_ notification: Notification) {
        editor.recheck()
        welcomePending = GettingStarted.shouldShow(trusted:editor.trusted)
        configureMenus()
        NSApp.servicesProvider = self
        shortcut = Shortcut { [weak self] in self?.beginSelection(hotkey:true) }
        refreshShortcut()
        editor.changeShortcut = { [weak self] in self?.changeShortcut() }
        editor.requestAccess = { [weak self] in self?.enableAccess() }
        editor.dismiss = { [weak self] in self?.closeEditor() }
        editor.replace = { [weak self] target, text in self?.replace(target, with: text) }
        window = EditorWindow(contentRect: NSRect(x: 0, y: 0, width: 620, height: 475),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                          backing: .buffered, defer: false)
        window.stylePromptCastWindow()
        window.title = "PromptCast"
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary]
        window.isMovableByWindowBackground = true
        window.level = .floating
        // The transparent title bar overlays our header. Reserve the native controls' space.
        let controls: [NSWindow.ButtonType] = [.closeButton, .miniaturizeButton, .zoomButton]
        let controlsEnd = controls.compactMap { window.standardWindowButton($0) }
            .map { $0.convert($0.bounds, to: nil).maxX }.max() ?? 0
        let view = NSHostingView(rootView: EditorView(editor: editor, headerInset: max(80, controlsEnd + 12)))
        view.sizingOptions = [.minSize]
        window.contentView = view
        editor.showProgress = { [weak self] busy in self?.showProgress(busy) }
        window.setContentSize(NSSize(width: 560, height: 395))
        window.center()
        if !CommandLine.arguments.contains("--background") {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                guard let self, self.showOnLaunch, self.quick == nil, !self.window.isVisible, self.welcomePanel == nil else { return }
                if self.welcomePending { self.showWelcome() }
                else { self.present(selection:nil) }
            }
        }
    }

    // Reuse the editor window so minimizing, screenshot exclusion and Stop all
    // keep the same lifetime. Restore the user's exact frame after the request.
    private func showProgress(_ busy: Bool) {
        if busy, let view = window.contentView, let activity = editor.activity, savedEditor == nil {
            let frame = window.frame
            savedEditor = (view, frame, window.styleMask)
            let area = window.screen?.visibleFrame ?? frame
            let mouse = NSEvent.mouseLocation
            let clicked = NSApp.currentEvent?.type == .leftMouseUp && frame.contains(mouse)
            let trigger = clicked ? mouse : NSPoint(x:frame.maxX - 66,y:frame.minY + 24)
            let placement = (editor.target == nil ? nil : editorAnchor)
                ?? Placement(anchor:CGRect(x:trigger.x-1,y:trigger.y-22,width:2,height:44), visible:area)
            let progressFrame = placement.petFrame
            let progress = NSHostingView(rootView: WorkingPet(activity:activity,compact:progressFrame.size == Placement.chipSize) {
                [weak self] in self?.editor.cancel()
            })
            progress.sizingOptions = []
            window.contentView = progress
            window.contentMinSize = .zero
            window.styleMask = .borderless
            window.title = "PromptCast"
            window.hasShadow = false
            window.setFrame(progressFrame,display:true)
        } else if !busy, let saved = savedEditor {
            savedEditor = nil
            window.styleMask = saved.style
            window.title = "PromptCast"
            window.stylePromptCastWindow()
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.contentView = saved.view
            window.setFrame(saved.frame,display:true)
        }
    }

    @MainActor private func configureMenus() {
        let menu = NSMenu()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Close", action: #selector(closeEditor), keyEquivalent: "w").target = self
        appMenu.addItem(withTitle: "Quit PromptCast", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = appMenu
        let edit = NSMenu(title: "Edit")
        for (title, action, key) in [("Undo","undo:","z"), ("Redo","redo:","Z"), ("Cut","cut:","x"),
                                      ("Copy","copy:","c"), ("Paste","paste:","v"), ("Select All","selectAll:","a")] {
            edit.addItem(withTitle: title, action: Selector(action), keyEquivalent: key)
        }
        menu.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = edit
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Minimize", action: #selector(NSWindow.performMiniaturize(_:)), keyEquivalent: "m")
        menu.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = windowMenu
        NSApp.mainMenu = menu
        status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        status.button?.image = PromptCastMark.menuIcon()
            ?? NSImage(systemSymbolName: "pencil", accessibilityDescription: "PromptCast")
        status.button?.toolTip = "PromptCast"
        let actions = NSMenu()
        actions.addItem(withTitle: "Use Selected Text", action: #selector(useSelection), keyEquivalent: "").target = self
        actions.addItem(withTitle: "Open PromptCast", action: #selector(openEditor), keyEquivalent: "").target = self
        actions.addItem(withTitle: "AI Service & Apps…", action: #selector(showServiceSettings), keyEquivalent: "").target = self
        actions.addItem(withTitle: "Getting Started…", action: #selector(showWelcome), keyEquivalent: "").target = self
        actions.addItem(withTitle: "Shortcut Setup…", action: #selector(enableAccess), keyEquivalent: "").target = self
        actions.addItem(withTitle: "Recheck Selection Access…", action: #selector(recheckAccess), keyEquivalent: "").target = self
        actions.addItem(withTitle: "Change Shortcut…", action: #selector(changeShortcut), keyEquivalent: "").target = self
        actions.addItem(withTitle:"Copy last answer",action:#selector(copyLastAnswer),keyEquivalent:"").target = self
        actions.addItem(withTitle:"Dismiss last answer",action:#selector(dismissLastAnswer),keyEquivalent:"").target = self
        actions.addItem(.separator())
        actions.addItem(withTitle: "Quit PromptCast", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        actions.delegate = self
        status.menu = actions
    }

    @objc private func copyLastAnswer() { if !editor.recovery.copy() { NSSound.beep() } }
    @objc private func dismissLastAnswer() { editor.recovery.dismiss() }

    func menuNeedsUpdate(_ menu: NSMenu) {
        guard menu === status.menu else { return }
        for item in menu.items where item.action == #selector(copyLastAnswer) || item.action == #selector(dismissLastAnswer) {
            item.isHidden = !editor.recovery.available
        }
        let receiptTag = 2301
        for item in menu.items where item.tag == receiptTag { menu.removeItem(item) }
        guard let receipt = ServiceSettings.shared.lastReceipt else { return }
        let lines = ["Last request · " + receipt.provider.rawValue, receipt.skill, receipt.counts] + receipt.details
        for (index,line) in lines.enumerated() {
            let item = NSMenuItem(title:line.count > 60 ? String(line.prefix(59)) + "…" : line,action:nil,keyEquivalent:"")
            item.tag = receiptTag
            item.indentationLevel = index == 0 ? 0 : 1
            item.toolTip = line
            menu.insertItem(item,at:menu.numberOfItems - 2)
        }
    }

    @objc private func showServiceSettings() {
        guard !editor.busy, quick == nil, !inserting else { NSSound.beep(); return }
        if settingsPanel == nil {
            let panel = NSPanel(contentRect:NSRect(x:0,y:0,width:370,height:440),
                                styleMask:[.titled,.closable,.fullSizeContentView],backing:.buffered,defer:false)
            panel.title = "AI Service & Apps"
            panel.titleVisibility = .hidden
            panel.titlebarAppearsTransparent = true
            panel.isFloatingPanel = true
            panel.isReleasedWhenClosed = false
            panel.hidesOnDeactivate = false
            panel.appearance = NSAppearance(named:.darkAqua)
            panel.isMovableByWindowBackground = true
            let view = NSHostingView(rootView:ServicePanel { [weak panel] in panel?.close() }.padding(.top,18))
            view.sizingOptions = [.minSize,.maxSize,.intrinsicContentSize]
            panel.contentView = view
            panel.setContentSize(view.fittingSize)
            panel.center()
            settingsPanel = panel
        }
        NSApp.activate()
        settingsPanel?.makeKeyAndOrderFront(nil)
        ServiceSettings.shared.refresh()
    }

    private func refreshShortcut() {
        guard let shortcut else { return }
        editor.registration = shortcut.combo.label + (shortcut.active ? " · Registered" : " · Registration failed")
        editor.shortcutLabel = shortcut.active ? shortcut.combo.label : "Unavailable"
        status.menu?.item(at: 0)?.title = "Use Selected Text     " + editor.shortcutLabel
    }

    @objc private func recheckAccess() {
        editor.trusted = AXIsProcessTrusted()
        let alert = NSAlert()
        alert.messageText = editor.trusted ? "macOS reports selection access" : "Selection access is unavailable"
        alert.informativeText = "In Privacy & Security, review the grant for this copy of PromptCast. If macOS offers an app list, choose only the editors you use. Try the shortcut with a sample selection in each editor to check its access. Screen recording is optional."
        alert.addButton(withTitle:"Done")
        alert.addButton(withTitle:"Shortcut Setup…")
        if alert.runModal() == .alertSecondButtonReturn { enableAccess() }
    }

    @objc private func showWelcome() { showGuide(.example) }
    @objc private func enableAccess() { showGuide(.shortcuts) }

    private func showGuide(_ page: GettingStarted.Page) {
        guard !editor.busy, !capturing, !inserting, quick == nil else { NSSound.beep(); return }
        showOnLaunch = false
        if page == .example, guide?.entry == .shortcuts { endGuide(open:false) }
        if let welcomePanel {
            guide?.navigate(page)
            NSApp.activate()
            welcomePanel.makeKeyAndOrderFront(nil)
            return
        }
        editor.recheck()
        let state = GettingStarted(page:page)
        let panel = NSPanel(contentRect:.zero,styleMask:[.titled,.closable,.fullSizeContentView],
                            backing:.buffered,defer:false)
        panel.title = "Getting Started with PromptCast"
        panel.stylePromptCastWindow()
        panel.titleVisibility = .hidden
        panel.titlebarAppearsTransparent = true
        panel.isFloatingPanel = window?.isVisible == true
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false
        panel.delegate = self
        let view = NSHostingView(rootView:GettingStartedView(guide:state,editor:editor,
            existingEditor:window?.isVisible == true || window?.isMiniaturized == true,
            openEditor:{ [weak self] in self?.endGuide(open:true) },
            dismiss:{ [weak self] in self?.endGuide(open:false) },
            openAccessSettings:{
                if let url = URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                    NSWorkspace.shared.open(url)
                }
            }))
        panel.contentView = view
        panel.setContentSize(view.fittingSize)
        panel.center()
        guide = state
        welcomePanel = panel
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
    }

    private func endGuide(open: Bool) {
        guard let panel = welcomePanel, let guide else { return }
        let selected = guide.page == .providers ? nil : guide.live
        guide.cancel()
        panel.orderOut(nil)
        panel.contentView = nil
        panel.delegate = nil
        self.guide = nil
        welcomePanel = nil
        if welcomePending {
            UserDefaults.standard.set(true,forKey:GettingStarted.completionKey)
            welcomePending = false
        }
        let preserveEditor = window.isVisible || window.isMiniaturized || editor.result != nil || !editor.source.isEmpty
        guard open else { return }
        if let selected, !preserveEditor { ServiceSettings.shared.choose(selected,refreshApps:false) }
        if preserveEditor {
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
            return
        }
        // Opening from the guide is always an empty editor. Never inspect the front app here.
        origin = nil
        present(selection:nil)
    }

    @objc private func useSelection() { beginSelection(hotkey:false) }

    private func beginSelection(hotkey: Bool) {
        let attempt = SelectionAttempt()
        if hotkey { editor.lastShortcut = attempt } else { editor.lastMenu = attempt }
        let record: (SelectionAttempt.Stage) -> Void = { [weak editor] stage in
            if hotkey { editor?.lastShortcut?.update(stage,for:attempt.id) }
            else { editor?.lastMenu?.update(stage,for:attempt.id) }
        }
        guard !inserting, !capturing, guide?.busy != true, window != nil, NSApp.modalWindow == nil else { record(.busy); return }
        if let quick { record(.existing); quick.raise(); return }
        guard let front = NSWorkspace.shared.frontmostApplication,
              front.processIdentifier != ProcessInfo.processInfo.processIdentifier else { record(.editor); openEditor(); return }
        editor.trusted = AXIsProcessTrusted()
        guard editor.trusted else {
            record(.denied)
            showGuide(.shortcuts)
            return
        }
        capturing = true
        let pointer = NSEvent.mouseLocation
        captureStatus.show(at:pointer)
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            guard front.isActive else {
                record(.focus)
                self.captureStatus.orderOut(nil)
                self.capturing = false
                return
            }
            self.capture(from:front,pointer:pointer,record:record)
        }
    }

    private func capture(from front: NSRunningApplication, pointer: NSPoint, record: @escaping (SelectionAttempt.Stage) -> Void) {
        let selection = Selection.read(from: front)
        DispatchQueue.main.asyncAfter(deadline: .now() + (selection == nil ? 0.18 : 0)) { [weak self] in
            guard let self else { return }
            defer {
                self.captureStatus.orderOut(nil)
                self.capturing = false
            }
            guard front.isActive else { record(.focus); return }
            guard let target = selection ?? Selection.read(from: front, allowCopy: true) else {
                record(.empty)
                self.captureStatus.orderOut(nil)
                let alert = NSAlert()
                alert.window.level = .modalPanel
                alert.messageText = "PromptCast couldn’t read selected text in \(front.localizedName ?? "this app")"
                alert.informativeText = "Select text in an editable field and press \(self.editor.shortcutLabel) again. If the app supports Services, you can also right-click and choose Services → Rewrite with PromptCast."
                alert.addButton(withTitle: "OK")
                alert.addButton(withTitle: self.window.isMiniaturized ? "Restore Editor" : "Open Editor")
                NSApp.activate()
                if alert.runModal() == .alertSecondButtonReturn { self.openEditor() }
                else { front.activate(options: []) }
                return
            }
            self.endGuide(open:false)
            let action = QuickAction(text: target.input, origin: target, placement: Placement.near(target,mouse:pointer))
            self.quick = action
            action.onFinish = { [weak self] in self?.quick = nil }
            action.show()
            record(.picker)
        }
    }

    @MainActor @objc func rewriteSelection(_ board: NSPasteboard, userData: String?,
                                error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        serve(board, refineImmediately: false, error: error)
    }

    @MainActor @objc func refineSelection(_ board: NSPasteboard, userData: String?,
                               error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        serve(board, refineImmediately: true, error: error)
    }

    @MainActor private func serve(_ board: NSPasteboard, refineImmediately: Bool,
                       error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        var references = [Links.Link]()
        guard quick == nil, !capturing, !inserting, guide?.busy != true, NSApp.modalWindow == nil,
              let text = Links.read(board, report:{ references = $0 }) else {
            error.pointee = "Finish the current action and select editable text first."
            return
        }
        showOnLaunch = false
        endGuide(open:false)
        let action = QuickAction(text:text,origin:nil,references:references)
        quick = action
        defer { quick = nil }
        guard let result = action.runService(refineImmediately: refineImmediately) else {
            // Returning the original input as a Service result triggers an
            // unwanted paste in WebKit. Leave the private return board empty.
            board.clearContents()
            return
        }
        editor.recovery.keep(result,references:references)
        if !Links.write(result,to:board,references:references) {
            error.pointee = "Could not return the result. Choose Copy last answer in PromptCast within one minute."
        }
    }

    @objc private func changeShortcut() {
        shortcut?.configure()
        refreshShortcut()
        if !window.isVisible && !window.isMiniaturized && welcomePanel == nil { NSApp.hide(nil) }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        editor.trusted = AXIsProcessTrusted()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        openEditor()
        return true
    }

    @objc private func openEditor() {
        guard !inserting, !capturing, window != nil else { return }
        showOnLaunch = false
        if let welcomePanel {
            NSApp.activate()
            welcomePanel.makeKeyAndOrderFront(nil)
            return
        }
        if welcomePending { showWelcome(); return }
        let hasDraft = editor.busy || editor.includeScreen || editor.result != nil || !editor.source.isEmpty
        if window.isMiniaturized || (window.isVisible && (hasDraft || window.isKeyWindow)) {
            NSApp.activate()
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
            return
        }
        let front = NSWorkspace.shared.frontmostApplication
        origin = front?.processIdentifier == ProcessInfo.processInfo.processIdentifier ? nil : front
        let selection = origin.flatMap { Selection.read(from: $0) }
        if selection == nil, let app = origin, app.bundleIdentifier == "com.tinyspeck.slackmacgap", AXIsProcessTrusted() {
            // Slack sometimes exposes its accessibility tree on the next run loop.
            capturing = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.18) { [weak self] in
                guard let self else { return }
                self.capturing = false
                guard app.isActive else { return }
                self.present(selection: Selection.read(from: app))
            }
        } else {
            present(selection: selection)
        }
    }

    private func present(selection: Selection?) {
        editorAnchor = selection.flatMap { Placement.near($0) }
        editor.start(selection)
        if let placement = editorAnchor {
            window.setFrameOrigin(placement.origin(for:window.frame.size))
        }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if sender === welcomePanel { endGuide(open:false); return false }
        closeEditor()
        return false
    }

    @objc private func closeEditor() {
        if welcomePanel?.isKeyWindow == true { endGuide(open:false); return }
        if let quick { quick.finish(); return }
        guard !inserting else { return }
        window.orderOut(nil)
        editor.reset()
        origin?.activate(options: [])
        origin = nil
        NSApp.hide(nil)
    }

    private func replace(_ selection: Selection, with text: String) {
        guard !inserting, !text.trimmed.isEmpty else { return }
        inserting = true
        window.orderOut(nil)
        selection.app.activate(options: [])
        Task { @MainActor [weak self] in
            let outcome = await selection.replace(with: text)
            guard let self else { return }
            self.inserting = false
            if outcome.shouldDismiss(result:text,copy:{ Links.write($0,to:.general,references:selection.references) }) {
                self.editor.reset()
                self.origin = nil
            } else {
                self.editor.notice = outcome.message
                NSApp.activate()
                self.window.makeKeyAndOrderFront(nil)
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) { guide?.cancel(); quick?.finish(); editor.cancel(); editor.recovery.dismiss() }
}

signal(SIGPIPE, SIG_IGN)
let app = NSApplication.shared
let delegate = MainActor.assumeIsolated { PromptCast() }
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
