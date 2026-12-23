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
for (title, key) in [("Cut", "x"), ("Copy", "c"), ("Paste", "v"), ("Select All", "a")] {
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
let web = WKWebView(frame: window.contentView!.bounds)
window.contentView = web
let html = Bundle.main.url(forResource: "Composer", withExtension: "html")!
web.loadFileURL(html, allowingReadAccessTo: html)
window.center()
window.makeKeyAndOrderFront(nil)
app.activate()
app.run()
