import AppKit
import Carbon.HIToolbox

@main struct ShortcutTest {
    static func main() throws {
        _ = NSApplication.shared
        let suite = "PromptCastTests." + UUID().uuidString
        let prefs = UserDefaults(suiteName: suite)!
        defer { prefs.removePersistentDomain(forName: suite) }
        func event(_ flags: NSEvent.ModifierFlags, key: Int = kVK_ANSI_R) -> NSEvent {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                             windowNumber: 0, context: nil, characters: "r", charactersIgnoringModifiers: "r",
                             isARepeat: false, keyCode: UInt16(key))!
        }
        precondition(KeyCombo.load(prefs) == .standard)
        precondition((try? KeyCombo.record(event([]))) == nil)
        precondition((try? KeyCombo.record(event([.shift]))) == nil)
        precondition((try? KeyCombo.record(event([.command], key: kVK_ANSI_M))) == nil)
        let input = event([.option, .control, .shift, .command])
        let first = try KeyCombo.record(input)
        // The physical R key can produce a different letter on non-English layouts.
        let letter = input.characters(byApplyingModifiers: [])!.uppercased()
        precondition(first.code == UInt32(kVK_ANSI_R) && first.label == "⌃ ⌥ ⇧ ⌘ " + letter)
        let next = KeyCombo(code: UInt32(kVK_ANSI_J), modifiers: first.modifiers, name: "J")
        var controller: Shortcut? = Shortcut(defaults: prefs) {}
        precondition(controller!.apply(first))
        precondition(controller!.apply(next))
        precondition(KeyCombo.load(prefs) == next)
        controller = nil
        let restored = Shortcut(defaults: prefs) {}
        precondition(restored.active && restored.combo == next)
        var taken: EventHotKeyRef?
        let registration = RegisterEventHotKey(first.code, first.modifiers, EventHotKeyID(signature: 0x54455354, id: 5),
                                                GetApplicationEventTarget(), UInt32(kEventHotKeyExclusive), &taken)
        precondition(registration == noErr)
        defer { if let taken { UnregisterEventHotKey(taken) } }
        precondition(!restored.apply(first))
        precondition(restored.active && restored.combo == next && KeyCombo.load(prefs) == next)
        print("PASS • recording, input validation, rebinding, persistence and handling an occupied shortcut.")
    }
}
