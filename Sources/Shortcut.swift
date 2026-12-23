import AppKit
import Carbon.HIToolbox

struct KeyCombo: Codable, Equatable {
    let code: UInt32
    let modifiers: UInt32
    let name: String

    static let standard = KeyCombo(code: UInt32(kVK_Space), modifiers: UInt32(controlKey | optionKey), name: "Space")
    static let preference = "openShortcut"

    var label: String {
        let symbols = [(controlKey, "⌃"), (optionKey, "⌥"), (shiftKey, "⇧"), (cmdKey, "⌘")]
        return (symbols.compactMap { modifiers & UInt32($0.0) != 0 ? $0.1 : nil } + [name]).joined(separator: " ")
    }

    static func load(_ defaults: UserDefaults) -> KeyCombo {
        guard let data = defaults.data(forKey: preference),
              let combo = try? JSONDecoder().decode(Self.self, from: data),
              combo.modifiers & UInt32(controlKey | optionKey | cmdKey) != 0 else { return .standard }
        return combo
    }

    static func record(_ event: NSEvent) throws -> KeyCombo {
        let flags = event.modifierFlags.intersection([.control, .option, .command, .shift])
        guard !flags.intersection([.control, .option, .command]).isEmpty else {
            throw DraftError("Include Control, Option or Command.")
        }
        let key = Int(event.keyCode)
        if (flags == .command && [kVK_ANSI_A, kVK_ANSI_C, kVK_ANSI_X, kVK_ANSI_V, kVK_ANSI_Z,
                                 kVK_ANSI_K, kVK_ANSI_M, kVK_ANSI_W, kVK_ANSI_Q, kVK_Return].contains(key))
            || (flags == [.command, .shift] && [kVK_ANSI_C, kVK_ANSI_V, kVK_ANSI_Z].contains(key)) {
            throw DraftError("PromptCast already uses that combination.")
        }
        var mods: UInt32 = 0
        if flags.contains(.control) { mods |= UInt32(controlKey) }
        if flags.contains(.option) { mods |= UInt32(optionKey) }
        if flags.contains(.command) { mods |= UInt32(cmdKey) }
        if flags.contains(.shift) { mods |= UInt32(shiftKey) }
        let special = [kVK_Space: "Space", kVK_Return: "Return", kVK_Tab: "Tab", kVK_Delete: "Delete",
                       kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓"]
        var name = special[key] ?? event.characters(byApplyingModifiers: [])?.uppercased() ?? ""
        if let scalar = name.unicodeScalars.first, (0xF704...0xF726).contains(scalar.value) {
            name = "F" + String(scalar.value - 0xF704 + 1)
        }
        guard !name.isEmpty, !name.unicodeScalars.contains(where: { $0.properties.generalCategory == .privateUse || $0.properties.generalCategory == .control }) else {
            throw DraftError("Try a letter, number or Space.")
        }
        return KeyCombo(code: UInt32(key), modifiers: mods, name: name)
    }
}

final class Shortcut {
    private var key: EventHotKeyRef?
    private var handler: EventHandlerRef?
    private let action: () -> Void
    var active: Bool { key != nil }
    private(set) var combo: KeyCombo
    private var recording = false
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard, action: @escaping () -> Void) {
        self.defaults = defaults
        combo = KeyCombo.load(defaults)
        self.action = action
        var kind = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyPressed))
        let status = InstallEventHandler(GetApplicationEventTarget(), { _, event, pointer in
            guard let pointer, let event else { return OSStatus(eventNotHandledErr) }
            var hotkey = EventHotKeyID()
            guard GetEventParameter(event, EventParamName(kEventParamDirectObject), EventParamType(typeEventHotKeyID),
                                    nil, MemoryLayout<EventHotKeyID>.size, nil, &hotkey) == noErr,
                  hotkey.signature == 0x444B6579 else { return OSStatus(eventNotHandledErr) }
            let shortcut = Unmanaged<Shortcut>.fromOpaque(pointer).takeUnretainedValue()
            if !shortcut.recording { shortcut.action() }
            return noErr
        }, 1, &kind, Unmanaged.passUnretained(self).toOpaque(), &handler)
        if status == noErr { _ = apply(combo, persist: false) }
    }

    func apply(_ next: KeyCombo, persist: Bool = true) -> Bool {
        guard handler != nil else { return false }
        if active && combo.code == next.code && combo.modifiers == next.modifiers { return true }
        var replacement: EventHotKeyRef?
        guard RegisterEventHotKey(next.code, next.modifiers, EventHotKeyID(signature: 0x444B6579, id: 1),
                                  GetApplicationEventTarget(), UInt32(kEventHotKeyExclusive), &replacement) == noErr,
              let replacement else { return false }
        if let key { UnregisterEventHotKey(key) }
        key = replacement
        combo = next
        if persist { defaults.set(try? JSONEncoder().encode(next), forKey: KeyCombo.preference) }
        return true
    }

    func configure() {
        guard !recording else { return }
        recording = true
        defer { recording = false }
        NSApp.activate()
        let dialog = NSAlert()
        dialog.messageText = "Change PromptCast shortcut"
        dialog.informativeText = "Press a new combination using Control, Option or Command. Choose a shortcut you don’t use in other apps."
        let save = dialog.addButton(withTitle: "Save")
        dialog.addButton(withTitle: "Cancel").keyEquivalent = "\u{1b}"
        dialog.addButton(withTitle: "Restore Default")
        let display = NSTextField(labelWithString: combo.label)
        display.frame = NSRect(x: 0, y: 0, width: 320, height: 38)
        display.alignment = .center
        display.font = .systemFont(ofSize: 18, weight: .medium)
        dialog.accessoryView = display
        dialog.window.level = .modalPanel
        var candidate = combo
        save.isEnabled = !active
        let monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard dialog.window.isKeyWindow else { return event }
            if event.keyCode == kVK_Escape || (event.keyCode == kVK_Return && event.modifierFlags.intersection([.control, .option, .shift, .command]).isEmpty) { return event }
            if event.isARepeat { return nil }
            do {
                candidate = try KeyCombo.record(event)
                display.stringValue = candidate.label
                display.font = .systemFont(ofSize: 18, weight: .medium)
                display.textColor = .labelColor
                save.isEnabled = true
            } catch {
                display.stringValue = error.localizedDescription
                display.font = .systemFont(ofSize: 13)
                display.textColor = .systemOrange
                save.isEnabled = false
            }
            return nil
        }
        defer { if let monitor { NSEvent.removeMonitor(monitor) } }
        while true {
            switch dialog.runModal() {
            case .alertFirstButtonReturn: break
            case .alertThirdButtonReturn: candidate = .standard
            default: return
            }
            if apply(candidate) { return }
            display.stringValue = candidate.label + " is unavailable. Try another."
            display.font = .systemFont(ofSize: 13)
            display.textColor = .systemOrange
            save.isEnabled = false
        }
    }

    deinit {
        if let key { UnregisterEventHotKey(key) }
        if let handler { RemoveEventHandler(handler) }
    }
}
