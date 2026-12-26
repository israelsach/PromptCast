import AppKit
import WebKit

// Standalone, local-only contenteditable fixture with an ordinary Edit menu.
// Inspect both the visible draft and the draft saved by the input handler.
let app = NSApplication.shared
app.setActivationPolicy(.regular)
let main = NSMenu()
let file = NSMenu(title: "Composer")
file.addItem(withTitle: "Quit", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
main.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = file
let edit = NSMenu(title: "Edit")
for (title, key) in [("Undo", "z"), ("Redo", "Z"), ("Cut", "x"), ("Copy", "c"), ("Paste", "v"), ("Select All", "a")] {
    let action = title == "Select All" ? "selectAll:" : title.lowercased() + ":"
    edit.addItem(withTitle: title, action: Selector(action), keyEquivalent: key)
}
main.addItem(withTitle: "", action: nil, keyEquivalent: "").submenu = edit
let services = NSMenu(title: "Services")
file.addItem(withTitle: "Services", action: nil, keyEquivalent: "").submenu = services
app.servicesMenu = services
app.mainMenu = main
let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 830, height: 500), styleMask: [.closable, .titled, .resizable], backing: .buffered, defer: false)
window.title = "PromptCast · Local composer"
window.isReleasedWhenClosed = false
// This fixture only has one editor. Address its native undo manager even
// when a test invokes a menu equivalent before the app becomes key.
final class ComposerView: WKWebView {
    @objc func undoEdit(_ sender: Any?) { undoManager?.undo() }
    @objc func redoEdit(_ sender: Any?) { undoManager?.redo() }
}
let web = ComposerView(frame:window.contentView!.bounds,configuration:WKWebViewConfiguration())
for (title,action) in [("Undo",#selector(ComposerView.undoEdit(_:))),("Redo",#selector(ComposerView.redoEdit(_:)))] {
    let item = edit.item(withTitle:title)!
    item.action = action
    item.target = web
}
window.contentView = web
let html = Bundle.main.url(forResource: "Composer", withExtension: "html")!
web.loadFileURL(html, allowingReadAccessTo: html)
window.center()
window.makeKeyAndOrderFront(nil)
app.activate()
// Exercise the actual Edit menu against a local WebKit edit, without using
// the system clipboard or a provider. A host paste still needs its own trial.
if CommandLine.arguments.contains("--check-undo") {
    Task { @MainActor in
        func check(_ condition: Bool, _ step: String) {
            if !condition { print("FAIL • WebComposer " + step); exit(1) }
        }
        @MainActor func evaluate(_ expression: String) async throws -> Bool {
            try await web.evaluateJavaScript(expression) as? Bool == true
        }
        @MainActor func waitFor(_ expression: String) async throws -> Bool {
            for _ in 0..<60 {
                if try await evaluate(expression) { return true }
                try await Task.sleep(nanoseconds:50_000_000)
            }
            return false
        }
        @MainActor func menuKey(redo: Bool) -> Bool {
            let event = NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:redo ? [.command,.shift] : [.command],
                timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:window.windowNumber,context:nil,
                characters:redo ? "Z" : "z",charactersIgnoringModifiers:redo ? "Z" : "z",isARepeat:false,keyCode:6)!
            return main.performKeyEquivalent(with:event)
        }
        do {
            for _ in 0..<100 where web.isLoading { try await Task.sleep(nanoseconds:50_000_000) }
            window.makeFirstResponder(web)
            check(try await evaluate("document.querySelector('#link').click(); restored() && savedLinks.length === 1"),"initial link")
            check(try await evaluate("document.execCommand('insertText',false,'23') && saved.textContent === 'Before | 23 | After' && !restored()"),"edit")
            check(try await waitFor("document.queryCommandEnabled('undo')"),"Undo availability")
            check(menuKey(redo:false),"Undo key")
            check(try await waitFor("restored() && changes === 2 && document.queryCommandEnabled('redo')"),"restored text, saved draft and link")
            check(menuKey(redo:true),"Redo key")
            check(try await waitFor("changes === 3 && saved.textContent === 'Before | 23 | After' && draft.innerText === saved.textContent && savedLinks.length === 0"),"redo")
            print("PASS • WebComposer Edit menu Undo and Redo restore visible and saved text and link state for a local edit.")
            exit(0)
        } catch { print("FAIL • WebComposer could not run the fixture"); exit(1) }
    }
}
app.run()
