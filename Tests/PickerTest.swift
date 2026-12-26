import AppKit
import SwiftUI

// Compile instead of Screenshot.swift. This fixture cannot capture the display
// or send a provider request. Hold the reply until the test releases it.
extension CodexRun {
    @MainActor static var submissions = 0
    @MainActor static var reply: ((Result<String,Error>) -> Void)?
    @MainActor func start(_ request: Transform, includeScreen: Bool, includeSlack: Bool, options: ContextOptions,
                          completion: @escaping (Result<String,Error>) -> Void) {
        precondition(!includeScreen && options.provider == Provider.current)
        Self.submissions += 1
        if let skill = request.selectedSkill { loadedSkills = [skill] }
        recordReviewedSources(options.claudeSources)
        Self.reply = completion
    }
}

@main struct PickerTest {
    @MainActor static func main() throws {
        _ = NSApplication.shared
        NSApp.setActivationPolicy(.accessory)
        let provider = Provider.current
        let visible = NSScreen.main!.visibleFrame
        let field = CGRect(x:visible.midX-240,y:visible.midY-120,width:480,height:145)
        let anchor = field.insetBy(dx:18,dy:28)
        let placement = Placement(anchor:anchor,visible:visible,composer:field)
        let skill = Skill(id:"brief",file:URL(fileURLWithPath:"/private/demo/brief/SKILL.md"),managed:true,claudeSource:"test@fixture")
        let refinement = Skill(id:"text-refinement",file:URL(fileURLWithPath:"/example/SKILL.md"),claudeSource:"Claude")
        let gate = DispatchSemaphore(value:0)
        let loader = SkillLoader { _,_,_ in
            guard gate.wait(timeout:.now()+10) == .success else { throw DraftError("Fixture timed out") }
            return [refinement,skill]
        }
        func pump(_ seconds: Double = 0.08) { RunLoop.main.run(until:Date(timeIntervalSinceNow:seconds)) }
        func wait(_ done: () -> Bool) {
            let limit = Date(timeIntervalSinceNow:3)
            while !done(), Date() < limit { pump(0.02) }
            precondition(done())
        }
        func panels() -> [NSWindow] { NSApp.windows.filter { $0.isVisible && $0.title == "PromptCast Selection" } }
        func key(_ panel: NSWindow, _ code: UInt16, _ value: String, command: Bool = false) {
            let event = NSEvent.keyEvent(with:.keyDown,location:.zero,modifierFlags:command ? .command : [],
                timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:panel.windowNumber,
                context:nil,characters:value,charactersIgnoringModifiers:value,isARepeat:false,keyCode:code)!
            if !command || !panel.performKeyEquivalent(with:event) { panel.sendEvent(event) }
            pump()
        }

        let settings = ServiceSettings.shared
        let draft = "What is 16 plus 7?"
        let action = QuickAction(text:draft,origin:nil,loader:loader,placement:placement)
        let start = ProcessInfo.processInfo.systemUptime
        func elapsed() -> Int { Int(1000*(ProcessInfo.processInfo.systemUptime-start)) }
        action.show()
        let shown = elapsed()
        action.show()
        precondition(panels().count == 1 && action.phase == .loading && action.mode == Transform.asPrompt)
        let panel = panels()[0]
        wait { panel.firstResponder is NSTextView }
        let ready = elapsed()
        key(panel,125,"\u{F701}")
        key(panel,36,"\r")
        precondition(action.busy && action.phase == .loading && CodexRun.submissions == 1)
        action.submit()
        action.raise()
        gate.signal()
        wait { action.phase == .ready && panel.frame.size == Placement.petSize }
        precondition(!panel.frame.intersects(field) && visible.contains(panel.frame))
        precondition(action.mode == Transform.asPrompt && CodexRun.submissions == 1)
        CodexRun.reply?(.success("23"))
        pump()
        let counts = provider == .claude ? "0 files · 0 app excerpts" : "0 files · 0 apps"
        precondition(panels().isEmpty && settings.lastReceipt?.counts == counts)
        print("PASS • \(provider.ask), one picker and one submission during discovery, pet outside multiline field. Picker \(shown) ms, keyboard ready \(ready) ms, simulated completion \(elapsed()) ms.")

        if provider == .codex { return }

        let filtered = QuickAction(text:draft,origin:nil,loader:loader,placement:placement)
        filtered.show()
        let search = panels()[0]
        wait { search.firstResponder is NSTextView }
        (search.firstResponder as! NSTextView).insertText("brief",replacementRange:NSRange(location:0,length:0))
        pump()
        gate.signal()
        wait { filtered.mode == "brief" }
        precondition((search.firstResponder as? NSTextView)?.string == "brief")
        filtered.finish()
        for text in ["$brief draft", "/brief draft", "Use brief for this draft", "Use my Text Refinement skill"] {
            precondition(ClaudePrompt(text,skills:[],catalogPending:true) != nil)
        }
        let named = QuickAction(text:"Use brief for the update",origin:nil,loader:loader,placement:placement)
        named.show()
        named.submit()
        precondition(named.needsSkillChoice && !named.busy)
        gate.signal()
        wait { named.phase == .ready }
        precondition(named.needsSkillChoice && CodexRun.submissions == 1)
        named.skillChoice = .textOnly
        precondition(!named.needsSkillChoice)
        named.finish()
        let failed = QuickAction(text:draft,origin:nil,loader:SkillLoader { _,_,_ in throw DraftError("Test") },placement:placement)
        failed.show()
        wait { failed.phase == .failed }
        precondition(failed.mode == Transform.asPrompt && CodexRun.submissions == 1)
        key(panels()[0],53,"\u{1B}")
        wait { panels().isEmpty }
        let missing = QuickAction(text:draft,origin:nil,loader:SkillLoader { _,_,_ in [] },placement:placement)
        missing.show(refineImmediately:true)
        wait { missing.phase == .ready }
        precondition(missing.mode.isEmpty && !missing.warning.isEmpty && CodexRun.submissions == 1)
        precondition(missing.missingRefinement && missing.warning.contains("Claude"))
        missing.mode = Transform.asPrompt
        precondition(!missing.missingRefinement && missing.warning.isEmpty && CodexRun.submissions == 1)
        missing.finish()
        print("PASS • pending search, named skill consent, explicit skip and missing immediate Refine skill.")

        let crowded = Placement(anchor:visible,visible:visible,composer:visible)
        let rewrite = QuickAction(text:"Synthetic draft",origin:nil,
                                  loader:SkillLoader { _,_,_ in [refinement] },placement:crowded)
        rewrite.show(refineImmediately:true)
        let chip = panels()[0]
        wait { rewrite.busy && chip.frame.size == Placement.chipSize }
        precondition(CodexRun.submissions == 2 && visible.contains(chip.frame))
        let changed = "Read https://example.org/new"
        CodexRun.reply?(.success(changed))
        wait { rewrite.needsReview && !rewrite.busy }
        precondition(rewrite.failedResult == changed && rewrite.warning.contains("example.org/new"))
        key(chip,36,"\r")
        precondition(chip.isVisible && rewrite.needsReview && CodexRun.submissions == 2)
        key(chip,53,"\u{1B}")
        wait { panels().isEmpty }
        let cancelled = QuickAction(text:draft,origin:nil,loader:SkillLoader { _,_,_ in [] },placement:crowded)
        cancelled.show()
        cancelled.submit()
        wait { panels().first?.frame.size == Placement.chipSize }
        key(panels()[0],53,"\u{1B}")
        wait { panels().isEmpty }
        CodexRun.reply?(.success("Late answer"))
        pump()
        precondition(panels().isEmpty && settings.lastReceipt?.skill == "text-refinement (Claude)")
        print("PASS • compact Stop via Esc, cancellation ignores late results, added URL held for approval.")

        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:false)
        defer { try? FileManager.default.removeItem(at:root) }
        try "Synthetic release plan".write(to:root.appendingPathComponent("plan.md"),atomically:true,encoding:.utf8)
        let scope = ClaudeScope(folderPath:root.resolvingSymlinksInPath().path,personal:false)!
        for count in 0...1 {
            let window = NSWindow(contentRect:NSRect(x:60,y:100,width:516,height:350),styleMask:[.titled],backing:.buffered,defer:false)
            var calls = [[ClaudeSource]]()
            let review = ClaudeReview(scope:scope,input:.prompt("release"))
            let view = NSHostingView(rootView:ClaudeReviewView(review:review,screen:false,compact:true,back:{},approve:{ calls.append($0) })
                .frame(width:516).fixedSize(horizontal:false,vertical:true).glass())
            window.contentView = view
            window.setContentSize(view.fittingSize)
            window.makeKeyAndOrderFront(nil)
            wait { window.firstResponder is NSTextView }
            let searchField = window.firstResponder as! NSTextView
            searchField.insertText("plan.md",replacementRange:NSRange(location:0,length:0))
            pump()
            key(window,36,"\r")
            pump(0.2)
            precondition(calls.isEmpty)
            if count == 1 {
                for type: NSEvent.EventType in [.leftMouseDown,.leftMouseUp] {
                    let event = NSEvent.mouseEvent(with:type,location:NSPoint(x:29,y:view.bounds.height-141),modifierFlags:[],
                        timestamp:ProcessInfo.processInfo.systemUptime,windowNumber:window.windowNumber,
                        context:nil,eventNumber:1,clickCount:1,pressure:1)!
                    window.sendEvent(event)
                }
                pump()
            }
            key(window,36,"\r")
            precondition(calls.isEmpty)
            key(window,36,"\r",command:true)
            key(window,36,"\r",command:true)
            precondition(calls.count == 1 && calls[0].count == count,"Unexpected review submissions for \(count) sources")
            window.orderOut(nil)
        }
        print("PASS • Return leaves review open, Command-Return submits once with zero or one checked source.")

        let run = CodexRun()
        run.loadedSkills = [skill]
        let link = ClaudeAppLink.inPrompt("https://github.com/example/sky/issues/42",allowed:[.github])[0]
        let excerpt = ClaudeSource(kind:.app,path:link.label,text:"PRIVATE",link:link)
        let local = ClaudeSource(kind:.excerpt,path:"private/demo/plan.md",text:"PRIVATE")
        run.recordReviewedSources([local,excerpt])
        let receipt = settings.record(run)
        precondition(receipt.counts == "1 file · 1 app excerpt" && receipt.apps == ["GitHub"])
        precondition(receipt.skill == "brief (test@fixture)" && receipt.files == ["plan.md"])
        for hidden in ["PRIVATE","example/sky","private/","SKILL.md"] { precondition(!receipt.description.contains(hidden)) }
        run.recordReviewedSources([excerpt,excerpt])
        precondition(RequestReceipt(run).counts == "0 files · 2 app excerpts")
        run.recordReviewedSources([local,excerpt])
        let editor = Editor(loader:SkillLoader { _,_,_ in [] })
        editor.start(nil)
        editor.source = draft
        editor.run()
        CodexRun.reply?(.success("23"))
        precondition(editor.result == "23" && editor.receipt?.skill == "No skill")
        settings.record(run)
        precondition(editor.receipt?.counts == "0 files · 0 app excerpts" && settings.lastReceipt == receipt)
        editor.result = nil
        precondition(editor.receipt == nil)
        editor.reset()
        print("PASS • checked and omitted excerpts, private paths excluded, result receipt independent of newer menu request.")
    }
}
