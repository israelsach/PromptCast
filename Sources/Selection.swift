import AppKit
import ApplicationServices
import Carbon.HIToolbox

private func readAX(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
    var result: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, name as CFString, &result) == .success else { return nil }
    return result
}

struct Selection {
    let app: NSRunningApplication
    let element: AXUIElement
    let text: String
    let range: CFRange?
    let window: AXUIElement?
    var linkedText: String?
    var references: [Links.Link] = []
    var input: String { linkedText ?? text }

    private static func element(_ object: CFTypeRef?) -> AXUIElement? {
        guard let object, CFGetTypeID(object) == AXUIElementGetTypeID() else { return nil }
        return (object as! AXUIElement)
    }

    static func read(from app: NSRunningApplication, allowCopy: Bool = false, captureLinks: Bool = true) -> Selection? {
        guard AXIsProcessTrusted(), !app.isTerminated else { return nil }
        let root = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(root, 0.4)
        if ["com.tinyspeck.slackmacgap", "com.google.Chrome", "company.thebrowser.Browser", "com.microsoft.edgemac", "com.brave.Browser"].contains(app.bundleIdentifier ?? "") {
            // Electron can defer exposing its editor to assistive applications.
            AXUIElementSetAttributeValue(root, "AXManualAccessibility" as CFString, kCFBooleanTrue)
        }
        guard let field = element(readAX(root, kAXFocusedUIElementAttribute)),
              readAX(field, kAXSubroleAttribute) as? String != kAXSecureTextFieldSubrole else { return nil }
        var range: CFRange?
        var selected = readAX(field, kAXSelectedTextAttribute) as? String
        var linkedText: String?
        var references = [Links.Link]()
        if let raw = readAX(field, kAXSelectedTextRangeAttribute), CFGetTypeID(raw) == AXValueGetTypeID() {
            var value = CFRange()
            if AXValueGetValue(raw as! AXValue, .cfRange, &value), value.location >= 0, value.length >= 0 {
                range = value
                if captureLinks, value.length > 0, value.length <= 256_000 {
                    var attributed: CFTypeRef?
                    if AXUIElementCopyParameterizedAttributeValue(field, kAXAttributedStringForRangeParameterizedAttribute as CFString,
                                                                  raw, &attributed) == .success,
                       let rich = attributed as? NSAttributedString {
                        let links = Links.attributed(rich) { raw in
                            guard let anchor = element(raw as CFTypeRef),
                                  let url = readAX(anchor, kAXURLAttribute) else { return nil }
                            return (url as? URL)?.absoluteString ?? (url as? String)
                        }
                        let base = selected.flatMap { $0.isEmpty ? nil : $0 } ?? rich.string
                        references = Links.aligned(base,rich:rich.string,links:links)
                        let expanded = Links.expand(base,links:references)
                        if expanded != base { linkedText = expanded }
                    }
                }
                if value.length > 0 && (selected ?? "").isEmpty {
                    var slice: CFTypeRef?
                    if AXUIElementCopyParameterizedAttributeValue(field, kAXStringForRangeParameterizedAttribute as CFString,
                                                                  raw, &slice) == .success {
                        selected = slice as? String
                    }
                }
            }
        }
        if (selected ?? "").isEmpty, let range, range.length > 0, let content = readAX(field, kAXValueAttribute) as? NSString,
           range.location <= content.length, range.length <= content.length - range.location {
            selected = content.substring(with: NSRange(location: range.location, length: range.length))
        }
        // Slack can expose a message chip as plain AX text even when Copy includes
        // an HTML anchor. Never use an old pasteboard or change the AX match text.
        let missing = (selected ?? "").isEmpty
        let slackCopy = captureLinks && linkedText == nil && app.bundleIdentifier == "com.tinyspeck.slackmacgap"
        if (missing ? allowCopy : slackCopy), range?.length != 0, app.isActive,
           let role = readAX(field, kAXRoleAttribute) as? String,
           [kAXTextFieldRole, kAXTextAreaRole, kAXComboBoxRole].contains(role)
            || (readAX(field, "AXEditable") as? Bool == true) {
            let board = NSPasteboard.general
            let before = board.changeCount
            if sendCommand(kVK_ANSI_C, to: app) {
                for _ in 0..<30 {
                    Thread.sleep(forTimeInterval: 0.01)
                    guard app.isActive else { return nil }
                    let generation = board.changeCount
                    if generation != before, let value = board.string(forType: .string) {
                        guard let current = element(readAX(root, kAXFocusedUIElementAttribute)),
                              CFEqual(field, current) else { return nil }
                        if missing { selected = value }
                        if captureLinks, let base = selected,
                           let expanded = Links.read(board, matching:base, report:{ references = $0 }), expanded != base {
                            linkedText = expanded
                        }
                        guard generation == board.changeCount, app.isActive else { return nil }
                        break
                    }
                }
            }
        }
        guard let text = selected, !text.trimmed.isEmpty else { return nil }
        return Selection(app: app, element: field, text: text, range: range,
                         window: element(readAX(root, kAXFocusedWindowAttribute)), linkedText: linkedText, references:references)
    }

    func matches(_ other: Selection, checkLinks: Bool = true) -> Bool {
        if checkLinks && linkedText != other.linkedText { return false }
        guard app.processIdentifier == other.app.processIdentifier, CFEqual(element, other.element),
              text == other.text, range?.location == other.range?.location,
              range?.length == other.range?.length else { return false }
        switch (window, other.window) {
        case (nil, nil): return true
        case let (a?, b?): return CFEqual(a, b)
        default: return false
        }
    }

    private func stillFocused() -> Bool {
        guard app.isActive, AXIsProcessTrusted(), !app.isTerminated else { return false }
        let root = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(root, 0.35)
        guard let field = Self.element(readAX(root, kAXFocusedUIElementAttribute)), CFEqual(element, field) else { return false }
        if let window {
            guard let current = Self.element(readAX(root, kAXFocusedWindowAttribute)), CFEqual(window, current) else { return false }
        }
        return true
    }

    // Use the host’s own Paste command so a contenteditable editor receives
    // a real paste/input event. A direct AXSelectedText assignment can bypass
    // the editor's internal state and disappear on the next render.
    private func pasteMenuItem() -> AXUIElement? {
        let root = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(root, 0.35)
        guard let bar = Self.element(readAX(root, kAXMenuBarAttribute)) else { return nil }
        func children(_ item: AXUIElement) -> [AXUIElement] {
            readAX(item, kAXChildrenAttribute) as? [AXUIElement] ?? []
        }
        let menus = children(bar)
        // Standard Edit position first, then the other top-level application menus.
        let ordered = Array(menus.dropFirst(3).prefix(1)) + Array(menus.dropFirst(2).prefix(1)) + Array(menus.dropFirst(4).prefix(4))
        for top in ordered {
            guard let menu = children(top).first else { continue }
            for item in children(menu) {
                guard let key = readAX(item, kAXMenuItemCmdCharAttribute) as? String, key.lowercased() == "v",
                      (readAX(item, kAXMenuItemCmdModifiersAttribute) as? NSNumber)?.intValue == 0,
                      (readAX(item, kAXEnabledAttribute) as? Bool) == true else { continue }
                return item
            }
        }
        return nil
    }

    private func readSlice(_ location: Int, length: Int) -> String? {
        guard length > 0 else { return nil }
        var span = CFRange(location: location, length: length)
        guard let parameter = AXValueCreate(.cfRange, &span) else { return nil }
        var string: CFTypeRef?
        guard AXUIElementCopyParameterizedAttributeValue(element, kAXStringForRangeParameterizedAttribute as CFString,
                                                         parameter, &string) == .success else { return nil }
        return string as? String
    }

    @MainActor
    func replace(with result: String) async -> ReplacementOutcome {
        guard !result.trimmed.isEmpty else { return .copyFailed }
        if text == result { return .identical }
        // A nonactivating panel normally leaves the original app active.
        // Only transfer focus back if PromptCast itself took it.
        if NSRunningApplication.current.isActive && !app.isActive { app.activate(options: []) }
        var selected = false
        for delay in [100, 120, 200, 300] {
            try? await Task.sleep(for: .milliseconds(delay))
            guard !Task.isCancelled else { return .selectionChanged }
            if stillFocused(), let current = Self.read(from: app, allowCopy: delay == 300, captureLinks: false) {
                guard matches(current, checkLinks: false) else { return .selectionChanged }
                selected = true
                break
            }
        }
        guard selected, stillFocused() else { return .selectionChanged }
        let item = pasteMenuItem()
        guard !Task.isCancelled, stillFocused(), let current = Self.read(from: app, allowCopy: true, captureLinks: linkedText != nil),
              matches(current), app.isActive else { return .selectionChanged }
        let before = readAX(element, kAXValueAttribute) as? String
        let span = range.map { NSRange(location: $0.location, length: $0.length) }
        var check = ReplacementCheck(original: text, replacement: result, range: span, before: before)
        let rich = Links.richText(result,references:references).string
        var richCheck = ReplacementCheck(original:text,replacement:rich,range:span,before:before)
        guard !Task.isCancelled, stillFocused() else { return .selectionChanged }
        let board = NSPasteboard.general
        guard Links.write(result,to:board,references:references) else { return .copyFailed }
        let written = board.changeCount
        func fallback() -> ReplacementOutcome {
            .afterUnconfirmedPaste(written:written,current:board.changeCount)
        }
        guard !Task.isCancelled, stillFocused(), board.changeCount == written else { return fallback() }
        let status = item.map { AXUIElementPerformAction($0, kAXPressAction as CFString) }
        // Never send a second paste after an accepted or timed-out menu action.
        if status == nil || status == .actionUnsupported || status == .notImplemented {
            guard !Task.isCancelled, stillFocused(), board.changeCount == written,
                  Self.sendCommand(kVK_ANSI_V, to: app) else { return fallback() }
        }
        // Wait for the browser to commit its state. Two consecutive reads
        // avoid accepting transient edits which are immediately reverted.
        for delay in [150, 210, 270, 350, 400] {
            try? await Task.sleep(for: .milliseconds(delay))
            guard !Task.isCancelled, stillFocused() else { return fallback() }
            let value = readAX(element, kAXValueAttribute) as? String
            var slice: String?
            if check.expected == nil || value == nil, let span,
               readSlice(span.location, length: span.length) != text {
                slice = readSlice(span.location, length: result.utf16.count)
            }
            if check.committed(value: value, slice: slice) { return .applied }
            if rich != result {
                var richSlice: String?
                if value == nil, let span { richSlice = readSlice(span.location,length:rich.utf16.count) }
                if richCheck.committed(value:value,slice:richSlice) { return .applied }
            }
        }
        return fallback()
    }

    private static func sendCommand(_ key: Int, to app: NSRunningApplication) -> Bool {
        guard app.isActive,
              let down = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(key), keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(key), keyDown: false) else { return false }
        for event in [down, up] {
            event.flags = .maskCommand
            event.postToPid(app.processIdentifier)
        }
        return true
    }
}

@discardableResult
func copyText(_ text: String) -> Bool {
    Links.write(text,to:.general)
}
