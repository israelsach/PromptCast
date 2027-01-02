import AppKit
import SwiftUI

// Compile instead of Screenshot.swift. This fixture cannot capture the display
// or send a provider request. Hold the reply until the test releases it.
extension CodexRun {
    @MainActor static var submissions = 0
    @MainActor static var reply: ((Result<String,Error>) -> Void)?
    @MainActor func start(_ request: Transform, includeScreen: Bool, includeSlack: Bool, options: ContextOptions,
                          completion: @escaping (Result<String,Error>) -> Void) {
        precondition(!includeScreen)
        if options.sampleOnly {
            guard case .prompt(let question,nil) = request else { fatalError("Unexpected skill") }
            precondition(GettingStarted.Example.allCases.contains { $0.question == question })
            precondition(!includeSlack && !options.enabled && options.approved.isEmpty)
            precondition(options.claudeSources.isEmpty && options.claudeApps.isEmpty)
            precondition(activity.provider == options.provider)
        } else {
            precondition(options.provider == Provider.current)
        }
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
        let inventory = [refinement,skill] + (1...32).map {
            Skill(id:"example-\($0)",file:URL(fileURLWithPath:"/private/demo/example-\($0)/SKILL.md"))
        }
        let gate = DispatchSemaphore(value:0)
        let catalog = SkillCatalog { _,_,_ in
            guard gate.wait(timeout:.now()+10) == .success else { throw DraftError("Fixture timed out") }
            return inventory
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

        do {
            precondition(GettingStarted.shouldShow(trusted:false) { _ in nil })
            precondition(!GettingStarted.shouldShow(trusted:true) { _ in nil })
            for key in [GettingStarted.completionKey,Provider.key,KeyCombo.preference,ClaudeScope.folderKey] {
                precondition(!GettingStarted.shouldShow(trusted:false) { $0 == key ? true : nil })
            }
            let account = ServiceSettings()
            let saved = account.approved
            let guide = GettingStarted(delay:.milliseconds(400))
            let original = Editor(loader:SkillLoader { _,_,_ in fatalError("Unexpected discovery") })
            original.source = "Synthetic draft"
            let welcome = NSPanel(contentRect:.zero,styleMask:[.titled,.closable,.fullSizeContentView],
                                  backing:.buffered,defer:false)
            let view = NSHostingView(rootView:GettingStartedView(guide:guide,editor:original,settings:account,
                openEditor:{ fatalError("Unexpected editor") },dismiss:{ fatalError("Unexpected dismissal") },
                openAccessSettings:{ fatalError("Unexpected prompt") }))
            welcome.contentView = view
            welcome.setContentSize(view.fittingSize)
            welcome.makeKeyAndOrderFront(nil)
            pump()
            key(welcome,36,"\r")
            precondition(guide.busy && guide.live == nil)
            key(welcome,53,"\u{1B}")
            precondition(!guide.busy && guide.answer == nil)
            for item in GettingStarted.Example.allCases {
                guide.select(item)
                guide.run()
                wait { guide.answer == item.preview }
            }
            precondition(account.status.isEmpty && !account.loading && CodexRun.submissions == 0)
            guide.navigate(.shortcuts)
            guide.navigate(.access)
            guide.back()
            precondition(guide.page == .shortcuts)
            guide.back()
            precondition(guide.page == .example)
            guide.navigate(.providers)
            account.refresh(accountsOnly:true) { $0 == .codex ? "CLI not found" : "Sign in required" }
            wait { !account.loading }
            precondition(account.status[.codex] == "CLI not found" && account.status[.claude] == "Sign in required")
            account.refresh(accountsOnly:true) { _ in "Signed in" }
            wait { !account.loading }
            precondition(account.available.isEmpty && account.approved == saved)
            let other: Provider = provider == .claude ? .codex : .claude
            guide.use(other)
            precondition(CodexRun.submissions == 0 && guide.answer == nil)
            guide.run()
            guide.run()
            precondition(CodexRun.submissions == 1 && guide.activity?.provider == other)
            let late = CodexRun.reply
            guide.cancel()
            guide.run()
            late?(.success("stale"))
            precondition(guide.busy && guide.answer == nil)
            CodexRun.reply?(.success(" "))
            precondition(!guide.busy && !guide.error.isEmpty)
            guide.run()
            CodexRun.reply?(.success("27"))
            let receipt = ServiceSettings.shared.lastReceipt
            precondition(receipt?.provider == other && receipt?.details == [] && receipt?.skills == [])
            precondition(guide.answer == "27" && original.source == "Synthetic draft" && Provider.current == provider)
            welcome.orderOut(nil)
            welcome.contentView = nil
            CodexRun.reply = nil
            CodexRun.submissions = 0
            print("PASS • first launch, Return, Esc, two offline demos, account states, sample isolation, late reply and retry.")
        }

        let recovery = ServiceRecovery()
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let url = "https://example.org/ref?q=test!"
        Links.write("Newer copy",to:board)
        let original = board.changeCount
        recovery.keep("Discard",references:[])
        recovery.dismiss()
        precondition(!recovery.copy(to:board) && original == board.changeCount)
        recovery.keep("Expires",references:[],seconds:0.045)
        wait { !recovery.available }
        precondition(!recovery.copy(to:board) && board.string(forType:.string) == "Newer copy")
        recovery.keep("Old",references:[],seconds:0.04)
        recovery.keep("Doc (\(url))",references:[Links.Link("Doc",url)!])
        pump()
        precondition(recovery.available && original == board.changeCount)
        precondition(recovery.copy(to:board) && !recovery.available && !recovery.copy(to:board))
        precondition(Links.html(board.data(forType:.html)!)!.links.first?.url == url)
        var event = SelectionAttempt()
        event.update(.denied,for:event.id)
        let earlier = event.id
        event = SelectionAttempt()
        event.update(.empty,for:earlier)
        precondition(event.stage == .reading)
        event.update(.picker,for:event.id)
        precondition(event.pickerMilliseconds != nil && event.summary.contains("Opened picker"))
        print("PASS • shortcut attempt isolation and timing, private-board recovery, dismissal, supersession and expiry.")

        let settings = ServiceSettings.shared
        let draft = "What is 16 plus 7?"
        let action = QuickAction(text:draft,origin:nil,loader:SkillLoader(catalog:catalog),placement:placement)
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

        let warm = QuickAction(text:draft,origin:nil,loader:SkillLoader(catalog:catalog),placement:placement)
        let reopened = elapsed()
        warm.show()
        precondition(warm.phase == .ready && warm.skills.count == inventory.count && panels().count == 1)
        let warmMS = elapsed() - reopened
        let warmPanel = panels()[0]
        wait { warmPanel.firstResponder is NSTextView }
        key(warmPanel,125,"\u{F701}")
        precondition(warm.mode == refinement.id)
        key(warmPanel,15,"r",command:true)
        precondition(warm.phase == .loading && warm.mode.isEmpty && warm.skills.isEmpty)
        key(warmPanel,36,"\r")
        gate.signal()
        wait { warm.phase == .ready }
        precondition(warm.mode.isEmpty && CodexRun.submissions == 1)
        warm.finish()
        let cachedEditor = Editor(loader:SkillLoader(catalog:catalog))
        cachedEditor.start(nil)
        precondition(cachedEditor.phase == .ready && cachedEditor.skills.count == inventory.count)
        if provider == .claude {
            cachedEditor.source = "$brief draft"
            precondition(cachedEditor.needsSkillChoice && !cachedEditor.canRun)
        }
        cachedEditor.source = draft
        cachedEditor.mode = skill.id
        cachedEditor.refreshSkills()
        precondition(cachedEditor.phase == .loading && !cachedEditor.canRun)
        gate.signal()
        wait { cachedEditor.phase == .ready }
        precondition(cachedEditor.hasSkillContext && !cachedEditor.canRun && cachedEditor.source == draft)
        cachedEditor.reset()
        precondition(!cachedEditor.hasSkillContext)
        print("PASS • \(provider.rawValue) cached picker with \(inventory.count) skills ready on show in \(warmMS) ms, arrows, ⌘R, no implicit submission and cached editor.")
        if provider == .codex { return }

        let loader = SkillLoader(catalog:catalog)
        catalog.invalidate(provider,settings.folder)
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
        catalog.invalidate(provider,settings.folder)
        named.show()
        named.submit()
        precondition(named.needsSkillChoice && !named.busy)
        gate.signal()
        wait { named.phase == .ready }
        precondition(named.needsSkillChoice && CodexRun.submissions == 1)
        named.skillChoice = .textOnly
        precondition(!named.needsSkillChoice)
        named.finish()
        let failed = QuickAction(text:"Use bullets for the update",origin:nil,loader:SkillLoader { _,_,_ in throw DraftError("Test") },placement:placement)
        failed.show()
        wait { failed.phase == .failed }
        precondition(failed.mode == Transform.asPrompt && CodexRun.submissions == 1)
        precondition(!failed.needsSkillChoice)
        key(panels()[0],53,"\u{1B}")
        wait { panels().isEmpty }
        let failedEditor = Editor(loader:SkillLoader { _,_,_ in throw DraftError("Fixture") })
        failedEditor.start(nil)
        failedEditor.source = "Use bullets for the update"
        wait { failedEditor.phase == .failed }
        precondition(failedEditor.canRun)
        for explicit in ["$brief draft", "/brief draft", "Use my brief skill"] {
            failedEditor.source = explicit
            precondition(!failedEditor.canRun)
            failedEditor.run()
            precondition(CodexRun.submissions == 1)
            failedEditor.skillChoice = .textOnly
            precondition(failedEditor.canRun)
        }
        print("PASS • failed discovery allows ordinary language and still gates explicit skill requests.")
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
                                  loader:SkillLoader(catalog:catalog),placement:crowded)
        rewrite.show(refineImmediately:true)
        precondition(rewrite.phase == .ready && rewrite.mode == refinement.id)
        let chip = panels()[0]
        wait { rewrite.busy && chip.frame.size == Placement.chipSize }
        precondition(CodexRun.submissions == 2 && visible.contains(chip.frame))
        let changed = "Read https://example.org/new?test=1#note and https://example.net/second"
        CodexRun.reply?(.success(changed))
        wait { rewrite.needsReview && !rewrite.busy }
        precondition(rewrite.failedResult == changed && rewrite.warning.contains("2 added"))
        precondition(rewrite.linkChanges?.added == ["https://example.org/new?test=1#note","https://example.net/second"])
        wait { chip.frame.height > 160 }
        let collapsed = chip.frame.height
        key(chip,37,"l",command:true)
        wait { chip.frame.height > collapsed + 100 }
        key(chip,37,"l",command:true)
        wait { chip.frame.height == collapsed }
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

        let edited = Editor(loader:SkillLoader { _,_,_ in [refinement] })
        edited.start(nil)
        wait { edited.phase == .ready }
        edited.source = "Original https://example.org/one"
        edited.mode = refinement.id
        edited.run()
        CodexRun.reply?(.success(changed))
        precondition(edited.linkChanges?.added.count == 2 && edited.linkChanges?.removed.count == 1)
        edited.result = edited.source
        precondition(edited.linkChanges == nil)
        edited.result = "Draft"
        precondition(edited.linkChanges?.removed == ["https://example.org/one"])
        edited.reset()
        precondition(edited.linkChanges == nil)
        print("PASS • editor link review tracks edits and clears with the result.")

        let ordinary = QuickAction(text:"Use bullets for the update",origin:nil,
                                   loader:SkillLoader { _,_,_ in throw DraftError("Fixture") },placement:placement)
        let prior = CodexRun.submissions
        ordinary.show()
        wait { ordinary.phase == .failed }
        precondition(CodexRun.submissions == prior)
        ordinary.submit()
        precondition(ordinary.busy && CodexRun.submissions == prior+1)
        ordinary.finish()
        let handle = NSPanel(contentRect:CGRect(origin:field.origin,size:Placement.chipSize),
                             styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        let view = NSHostingView(rootView:WorkingPet(activity:WorkActivity(),compact:true,stop:{}))
        handle.contentView = view
        handle.orderFrontRegardless()
        pump()
        for point in [CGPoint(x:23,y:17),CGPoint(x:101,y:14)] {
            precondition(view.hitTest(point)?.toolTip == "Drag to move")
        }
        precondition(view.hitTest(CGPoint(x:144,y:16))?.toolTip != "Drag to move")
        handle.orderOut(nil)
        print("PASS • compact nonactivating panel label hit area excludes Stop. Physical displacement remains untested.")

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
