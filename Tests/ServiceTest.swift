import AppKit

@main struct ServiceTest {
    static func main() {
        _ = NSApplication.shared
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let text = CommandLine.arguments.dropFirst().first ?? "hey can u share the notes after the meetign?"
        board.setString(text, forType: .string)
        guard NSPerformService("Rewrite with PromptCast", board) else {
            print("Service unavailable or cancelled.")
            exit(1)
        }
        let result = board.string(forType: .string) ?? ""
        if result.isEmpty || result == text { exit(1) }
        print("PASS • Service returned changed text.")
    }
}
