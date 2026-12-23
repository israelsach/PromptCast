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
        let near = CGRect(origin:high.petOrigin(),size:pet)
        precondition(near.minX + Placement.catCenter == selection.midX && near.maxY == selection.minY - 3)
        let low = Placement(anchor:CGRect(x:1420,y:40,width:10,height:20),visible:screen)
        precondition(low.origin(for:picker).y == 70)
        let second = CGRect(x:-1440,y:900,width:1440,height:900)
        let external = Placement.appKitRect(CGRect(x:-1439,y:-450,width:120,height:25),primaryTop:900)
        precondition(second.contains(external))
        let left = Placement(anchor:external,visible:second)
        let tall = Placement(anchor:CGRect(x:820,y:5,width:180,height:885),visible:screen)
        for placement in [low,high,left,tall,Placement(anchor:CGRect(x:0,y:0,width:0,height:0),visible:screen)] {
            let progress = CGRect(origin:placement.petOrigin(),size:pet)
            precondition(placement.visible.contains(progress) && !progress.intersects(placement.anchor))
            for size in [picker,pet,CGSize(width:516,height:410)] {
                let frame = CGRect(origin:placement.origin(for:size),size:size)
                precondition(placement.visible.contains(frame) && !frame.intersects(placement.anchor))
            }
        }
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
        for outcome in [ReplacementOutcome.selectionChanged, .unconfirmed] {
            board.clearContents()
            board.setString("previous", forType: .string)
            var copies = 0
            let dismiss = outcome.shouldDismiss(result: answer) { result in
                copies += 1
                board.clearContents()
                return board.setString(result, forType: .string)
            }
            precondition(dismiss && copies == 1 && board.string(forType: .string) == answer)
            precondition(!outcome.shouldDismiss(result: answer) { _ in false })
            precondition(!outcome.shouldDismiss(result: " ") { _ in fatalError("Empty result copied") })
        }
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
