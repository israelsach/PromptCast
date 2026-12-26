import Foundation

enum ReplacementOutcome: Equatable {
    case applied, identical, selectionChanged, onClipboard, copyFailed

    // Paste already required a successful clipboard write. A later clipboard
    // owner must not be overwritten while we wait for the editor to settle.
    static func afterUnconfirmedPaste(written: Int, current: Int) -> Self {
        written == current ? .onClipboard : .copyFailed
    }

    // A changed selection must never receive a paste. An unconfirmed paste
    // might already have worked, so only copy the answer and never paste twice.
    func shouldDismiss(result: String, copy: (String) -> Bool) -> Bool {
        switch self {
        case .applied, .onClipboard: return true
        case .identical, .copyFailed: return false
        case .selectionChanged:
            return !result.trimmed.isEmpty && copy(result)
        }
    }

    var message: String {
        switch self {
        case .applied, .onClipboard: return ""
        case .identical: return "The result matches the original text. Try adding a more specific instruction."
        case .selectionChanged: return "The selection changed and the result couldn’t be copied. Select the result or try copying again."
        case .copyFailed: return "Check the draft. The result may need to be copied manually."
        }
    }
}

// Only the expected text at the original position proves a replacement.
// The editor may accept an accessibility request without updating its draft.
struct ReplacementCheck {
    let original: String
    let replacement: String
    let range: NSRange?
    let before: String?
    private var previousMatch = false

    init(original: String, replacement: String, range: NSRange?, before: String?) {
        self.original = original
        self.replacement = replacement
        self.range = range
        self.before = before
    }

    static func normalized(_ text: String) -> String {
        text.replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: "\u{a0}", with: " ")
            .replacingOccurrences(of: "\u{200b}", with: "")
    }

    var expected: String? {
        guard let before else { return nil }
        if let range, let start = Range(range, in: before),
           Self.normalized(String(before[start])) == Self.normalized(original) {
            return before.replacingCharacters(in: start, with: replacement)
        }
        if Self.normalized(before) == Self.normalized(original) { return replacement }
        // Some browser editors give a text selection but no character offsets.
        guard let only = before.range(of: original), before.range(of: original, options: .backwards) == only else { return nil }
        return before.replacingCharacters(in: only, with: replacement)
    }

    mutating func committed(value: String?, slice: String? = nil) -> Bool {
        let matches = confirms(value: value, slice: slice)
        defer { previousMatch = matches }
        return previousMatch && matches
    }

    private func confirms(value: String?, slice: String?) -> Bool {
        if let value, let before, !before.isEmpty {
            guard value != before else { return false }
            if let expected {
                return Self.normalized(value) == Self.normalized(expected)
            }
        }
        guard let slice else { return false }
        return Self.normalized(slice) == Self.normalized(replacement)
    }
}
