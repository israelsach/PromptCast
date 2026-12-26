import AppKit

@main struct SelectionTest {
    static func main() throws {
        let screen = CGRect(x:0,y:0,width:1440,height:900)
        let picker = CGSize(width:516,height:358)
        let pet = Placement.petSize
        let selection = Placement.appKitRect(CGRect(x:600,y:100,width:100,height:22),primaryTop:900)
        precondition(selection.minY == 778)
        let high = Placement(anchor:selection,visible:screen)
        for size in [picker,pet] {
            let frame = CGRect(origin:high.origin(for:size),size:size)
            precondition(frame.maxY == selection.minY-10 && frame.midX == selection.midX)
        }
        let near = high.petFrame
        precondition(near.minX + Placement.catCenter == selection.midX && near.maxY <= selection.minY - 7)
        let low = Placement(anchor:CGRect(x:1420,y:40,width:10,height:20),visible:screen)
        precondition(low.origin(for:picker).y == 70)
        let second = CGRect(x:-1440,y:900,width:1440,height:900)
        let external = Placement.appKitRect(CGRect(x:-1439,y:-450,width:120,height:25),primaryTop:900)
        precondition(second.contains(external))
        let left = Placement(anchor:external,visible:second)
        let tall = Placement(anchor:CGRect(x:820,y:5,width:180,height:885),visible:screen)
        for placement in [low,high,left,tall,Placement(anchor:CGRect(x:0,y:0,width:0,height:0),visible:screen)] {
            let progress = placement.petFrame
            precondition(placement.visible.contains(progress) && !progress.intersects(placement.anchor))
            for size in [picker,pet,CGSize(width:516,height:410)] {
                let frame = CGRect(origin:placement.origin(for:size),size:size)
                precondition(placement.visible.contains(frame) && !frame.intersects(placement.anchor))
            }
        }
        for display in [screen,second] {
            for height in [12.0,200.0,display.height-64] {
                let draft = CGRect(x:display.minX+100,y:display.minY+height,width:455,height:48)
                let chip = CGRect(x:draft.minX+333,y:draft.minY+39,width:0,height:0)
                let field = draft.insetBy(dx:-40,dy:-8)
                let partial = CGRect(x:draft.minX+5,y:draft.minY+24,width:438,height:24)
                for bounds in [draft,chip,partial,partial.offsetBy(dx:0,dy:-24)] {
                    for composer in [nil,field] as [CGRect?] {
                        let location = Placement(anchor:bounds,visible:display,composer:composer)
                        let frame = location.petFrame
                        precondition(location.visible.contains(frame) && !frame.intersects(draft))
                        if let composer { precondition(!frame.intersects(composer)) }
                    }
                }
            }
        }
        let fullScreen = CGRect(x:0,y:0,width:1280,height:800)
        for height: CGFloat in [42,120,400,690,770] {
            let field = CGRect(x:20,y:(800-height)/2,width:1240,height:height)
            let line = CGRect(x:25,y:field.maxY-24,width:1190,height:22)
            for bounds in [line,CGRect(origin:CGPoint(x:640,y:400),size:.zero),field] {
                let placement = Placement(anchor:bounds,visible:fullScreen,composer:field)
                let frame = placement.petFrame
                precondition(placement.visible.contains(frame))
                if height <= 690 { precondition(!frame.intersects(field)) }
                if height == 770 && bounds == field {
                    precondition(frame.size == Placement.chipSize)
                } else { precondition(!frame.intersects(bounds)) }
            }
        }
        print("PASS • 15 large-field layouts, compact progress when full pet would overlap.")
        print("PASS • wrapped draft, missing bounds and partial lines on two displays.")
        print("PASS • selection placement, pointer fallback, multiple displays, edges and pet resizing.")
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        let url = "https://sample.slack.com/archives/C123/p1234567890123456?thread_ts=1.2&cid=C123"
        let label = "Thread & notes"
        let selected = "👋 מה? \(label)"
        let expanded = "\(selected) (\(url))"
        let markup = """
        <a href="https://wrong.example/">Thread &amp; notes</a><!--StartFragment--><p>👋 מה? <a href="\(url.replacingOccurrences(of: "&", with: "&amp;"))"><span>Thread</span> &amp; notes</a></p><!--EndFragment-->
        """
        board.setString(markup, forType: .html)
        precondition(Links.read(board) == expanded)
        board.setString(selected, forType: .string)
        precondition(Links.read(board, matching: selected) == expanded)
        board.setString("<a href='\(url)'>Message</a>", forType: .html)
        precondition(Links.read(board, matching: selected) == expanded)
        let prompt = try Transform.selection(expanded, mode: Transform.asPrompt, skills: [])
        let payload = String(decoding: try prompt.request(), as: UTF8.self)
        precondition(payload.contains(url) && !payload.contains("wrong.example"))
        board.clearContents()
        board.setString("👋 מה? \(url)", forType: .string)
        precondition(Links.read(board, matching: selected) == expanded)
        precondition(Links.read(board, matching: "unrelated") == "unrelated")
        board.clearContents()
        let rich = NSMutableAttributedString(string: selected)
        let span = (selected as NSString).range(of: label)
        rich.addAttribute(.link, value: URL(string: url)!, range: span)
        rich.addAttribute(.foregroundColor, value: NSColor.red, range: NSRange(location: span.location, length: 3))
        let rtf = try rich.data(from: NSRange(location: 0, length: rich.length), documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
        board.setData(rtf, forType: .rtf)
        precondition(Links.read(board) == expanded)
        let ax = NSAttributedString(string: label, attributes: [NSAttributedString.Key("AXLink"): AXUIElementCreateSystemWide()])
        let axLinks = Links.attributed(ax) { _ in url }
        precondition(Links.expand(label, links: axLinks) == "\(label) (\(url))")
        board.clearContents()
        board.setString("See See See", forType: .string)
        board.setString("See <a href='https://a.example'>See</a> <a href='https://b.example'>See</a>", forType: .html)
        precondition(Links.read(board) == "See See (https://a.example) See (https://b.example)")
        board.clearContents()
        board.setString("X", forType: .string)
        for bad in ["file:///private", "javascript:alert(1)", "https://user:secret@example.org", "/relative"] {
            board.setString("<a href='\(bad)'>X</a>", forType: .html)
            precondition(Links.read(board) == "X")
        }
        board.clearContents()
        board.setString(url, forType: .string)
        board.setString(url, forType: .URL)
        precondition(Links.read(board) == url)
        print("PASS • AX, HTML, Slack URL substitution, RTF, plain URLs, repeated labels and prompt payload.")
        let epic = "https://issues.example.com/browse/DEMO-123?view=all&filter=a%2Bb#detail"
        let next = "https://issues.example.com/browse/DEMO-124?view=all#release"
        let anchor = "<a href='\(epic.replacingOccurrences(of:"&",with:"&amp;"))'>Delivery epic</a>"
        let demo = Skill(id:"example",file:URL(fileURLWithPath:#filePath))
        let base = "https://example.org/ref?q=value"
        for ending in ["!",".","?",":",";",",",")","%21","%2E","%3F","%3A","%3B","%2C","%29"] {
            let exact = base + ending
            let reference = Links.Link("Doc",exact)!
            let phrase = "Doc (\(exact))"
            precondition(Links.destinations(phrase).map(\.url) == [exact])
            precondition(Links.review(.apply(demo,to:phrase),result:phrase,notice:"",references:[reference]).isEmpty)
            precondition(!Links.review(.apply(demo,to:base),result:exact,notice:"").isEmpty)
            precondition(Links.write(phrase,to:board,references:[reference]))
            let html = Links.html(board.data(forType:.html)!)!
            let rich = NSAttributedString(rtf:board.data(forType:.rtf)!,documentAttributes:nil)!
            precondition(html.text == "Doc" && html.links.map(\.url) == [exact])
            precondition(rich.string == "Doc" && Links.attributed(rich).map(\.url) == [exact])
            precondition(Links.read(board) == phrase)
        }
        let longURL = base + String(repeating:"z",count:170) + "#keep"
        let diff = Links.changes(from:epic+" "+base,to:[epic,next,longURL,epic,next].joined(separator:" "))!
        precondition(diff.added == [next,longURL] && diff.removed == [base] && diff.repeated == [epic,next])
        precondition(diff.entries.count == 5 && diff.entries[1].hasSuffix(longURL))
        precondition(diff.summary == "2 added · 1 removed · 2 repeated")
        print("PASS • labelled literal and encoded query endings in HTML and RTF, complete link changes.")
        for wrapper in ["“”","‘’","``","''","«»","()","<>","[]"] {
            let quoted = String(wrapper.first!) + epic + String(wrapper.last!)
            precondition(Links.destinations(quoted).map(\.url) == [epic])
            precondition(Links.attributed(Links.richText(quoted,references:[])).map(\.url) == [epic])
        }
        for edit in [Transform.apply(demo,to:epic),.prompt(epic,skill:demo)] {
            let warning = Links.review(edit,result:epic + " " + next,notice:"")
            precondition(warning.contains("New link added") && warning.contains(next))
            precondition(!Links.review(edit,result:epic+" "+epic,notice:"").isEmpty)
            precondition(Links.review(edit,result:"“"+epic+"”",notice:"").isEmpty)
        }
        precondition(!Links.review(.apply(demo,to:"draft"),result:next,notice:"").isEmpty)
        precondition(Links.review(.prompt("Find a link"),result:next,notice:"").isEmpty)
        precondition(Links.review(.apply(demo,to:epic+" "+next),result:next+" "+epic,notice:"").isEmpty)
        let many = Array(repeating:epic,count:256).joined(separator:" ")
        precondition(!Links.review(.apply(demo,to:many),result:many+" "+next,notice:"").isEmpty)
        print("PASS • new, repeated and reordered URLs, plain questions, quoted rich text and link overflow.")
        for label in ["Delivery epic","DEMO-123",epic] {
            let input = "Attached epic: " + label
            board.clearContents()
            board.setString(input,forType:.string)
            board.setString("<a href='https://outside.example'>Other</a><!--StartFragment-->Attached epic: \(anchor)<!--EndFragment-->",forType:.html)
            var refs = [Links.Link]()
            let expanded = Links.read(board,matching:input,report:{refs=$0})!
            let expected = label == epic ? input : input+" (\(epic))"
            precondition(expanded == expected)
            let skill = Transform.apply(demo,to:expanded)
            let data = try skill.request()
            let payload = try JSONSerialization.jsonObject(with:data[data.firstIndex(of:123)!...]) as! [String:String]
            precondition(payload["sourceText"] == expected)
            precondition(Links.review(skill,result:input+" with no reference",notice:"").isEmpty == (label == epic))
            precondition(!Links.review(skill,result:expanded.replacingOccurrences(of:"#detail",with:"#different"),notice:"").isEmpty)
            precondition(Links.review(skill,result:expanded,notice:"").isEmpty)
            precondition(Links.review(.prompt(expanded),result:"no references",notice:"").isEmpty)
            precondition(!Links.review(.prompt(expanded,skill:demo),result:"no references",notice:"").isEmpty)
            precondition(Links.review(.prompt(expanded),result:"needs context",notice:"Unavailable") == "Unavailable")
            let output = expanded.replacingOccurrences(of:"Attached epic:",with:"Please review:")
            precondition(Links.write(output,to:board,references:refs))
            precondition(board.string(forType:.string) == output)
            let html = Links.html(board.data(forType:.html)!)!
            precondition(html.links.map(\.url) == [epic] && html.links[0].label == label)
            let rich = try NSAttributedString(data:board.data(forType:.rtf)!,options:[.documentType:NSAttributedString.DocumentType.rtf],documentAttributes:nil)
            precondition(Links.attributed(rich).map(\.url) == [epic])
            precondition(Links.read(board) == output)
        }
        board.clearContents()
        board.setString("DEMO-123",forType:.string)
        board.setString(anchor,forType:.html)
        precondition(Links.read(board) == "DEMO-123 (\(epic))")
        precondition(Links.read(board,matching:"unrelated") == "unrelated")
        board.clearContents()
        board.setString("Delivery epic",forType:.string)
        board.setString("Outside \(anchor) not selected",forType:.html)
        precondition(Links.read(board) == "Delivery epic")
        board.clearContents()
        board.setString("Delivery epic and Delivery epic",forType:.string)
        board.setString(anchor+" and <a href='\(next)'>Delivery epic</a>",forType:.html)
        var references = [Links.Link]()
        let both = Links.read(board,report:{ references = $0 })!
        precondition(both == "Delivery epic (\(epic)) and Delivery epic (\(next))")
        precondition(ReplacementOutcome.selectionChanged.shouldDismiss(result:both,copy:{ Links.write($0,to:board,references:references) }))
        precondition(Links.html(board.data(forType:.html)!)!.links.map(\.url) == [epic,next])
        precondition(board.string(forType:.string) == both)
        precondition(Links.destinations("[Delivery epic](\(epic))").map(\.url) == [epic])
        print("PASS • chip, title, bare URL, query, fragment, duplicate labels, rich paste, plain fallback and dropped-link review.")
        let app = NSRunningApplication.current
        let field = AXUIElementCreateApplication(app.processIdentifier)
        let other = AXUIElementCreateSystemWide()
        func sample(_ text: String, offset: Int = 3, element: AXUIElement? = nil, window: AXUIElement? = nil) -> Selection {
            Selection(app: app, element: element ?? field, text: text,
                      range: CFRange(location: offset, length: text.utf16.count), window: window)
        }
        var linked = sample(selected)
        linked.linkedText = expanded
        var changed = linked
        changed.linkedText = expanded + "#changed"
        precondition(linked.text == selected && linked.input == expanded)
        precondition(!linked.matches(changed) && !linked.matches(sample(selected)))
        let initial = sample("👋 Draft")
        precondition(initial.matches(sample("👋 Draft")))
        precondition(!initial.matches(sample("👋 Other")))
        precondition(!initial.matches(sample("👋 Draft", offset: 20)))
        precondition(!initial.matches(sample("👋 Draft", element: other)))
        precondition(!initial.matches(sample("👋 Draft", window: other)))
        print("PASS • changed text, range, field and window all prevented a selection match.")
        let answer = "Here’s the result 👋\nשורה שנייה"
        var copies = 0
        let lost = ReplacementOutcome.selectionChanged
        let dismiss = lost.shouldDismiss(result:answer) { result in
            copies += 1
            return Links.write(result,to:board)
        }
        precondition(dismiss && copies == 1 && board.string(forType:.string) == answer)
        precondition(!lost.shouldDismiss(result:answer) { _ in false })
        precondition(!lost.shouldDismiss(result:" ") { _ in fatalError("Empty result copied") })
        let written = board.changeCount
        let held = ReplacementOutcome.afterUnconfirmedPaste(written:written,current:board.changeCount)
        precondition(held.shouldDismiss(result:answer) { _ in fatalError("Duplicate fallback write") })
        precondition(board.changeCount == written)
        Links.write("New clipboard owner",to:board)
        let changedBoard = ReplacementOutcome.afterUnconfirmedPaste(written:written,current:board.changeCount)
        precondition(!changedBoard.shouldDismiss(result:answer) { _ in fatalError("Overwrote new clipboard owner") })
        precondition(board.string(forType:.string) == "New clipboard owner")
        precondition(ReplacementOutcome.applied.shouldDismiss(result: answer) { _ in fatalError("Duplicate copy") })
        precondition(!ReplacementOutcome.identical.shouldDismiss(result: answer) { _ in fatalError("Unexpected copy") })
        print("PASS • lost selection and unconfirmed edits copy once and dismiss. Failed copies retain the answer.")
        let before = "👋 Before | noets | After"
        let after = "👋 Before | notes | After"
        var check = ReplacementCheck(original: "noets", replacement: "notes",
                                     range: (before as NSString).range(of: "noets"), before: before)
        precondition(check.expected == after)
        for _ in 0..<5 { precondition(!check.committed(value: before)) }
        precondition(!check.committed(value: after))
        precondition(!check.committed(value: before))
        precondition(!check.committed(value: "notes"))
        precondition(!check.committed(value: "notes"))
        precondition(!check.committed(value: after))
        precondition(check.committed(value: after))
        var missing = ReplacementCheck(original: "noets", replacement: "notes", range: nil, before: nil)
        precondition(!missing.committed(value: nil))
        precondition(!missing.committed(value: nil, slice: "notes"))
        precondition(missing.committed(value: nil, slice: "notes"))
        var chat = ReplacementCheck(original: "hey there", replacement: "Hi!\nHow are you?", range: nil, before: "hey there")
        precondition(!chat.committed(value: "Hi!\r\nHow\u{a0}are you?"))
        precondition(chat.committed(value: "Hi!\nHow are you?"))
        var repeated = ReplacementCheck(original: "helo", replacement: "hello",
                                        range: NSRange(location: 5, length: 4), before: "helo helo")
        precondition(!repeated.committed(value: "hello helo"))
        precondition(!repeated.committed(value: "hello helo"))
        precondition(!repeated.committed(value: "helo hello"))
        precondition(repeated.committed(value: "helo hello"))
        print("PASS • rejected, reverted, delayed, repeated and partial edits, emoji and browser whitespace.")
    }
}
