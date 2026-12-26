import AppKit
import libxml2

// Keep the host's plain text intact for replacement checks. Only the preview
// and Codex input get the destinations of links in the selected fragment.
enum Links {
    struct Link {
        let label: String
        let url: String
        let range: NSRange?

        init?(_ label: String, _ raw: String?, range: NSRange? = nil) {
            guard let raw = raw?.trimmed, raw.utf8.count <= 8192,
                  let url = URL(string: raw), ["http", "https"].contains(url.scheme?.lowercased()),
                  let host = url.host, !host.isEmpty, url.user == nil, url.password == nil else { return nil }
            self.label = label
            self.url = url.absoluteString
            self.range = range
        }
    }

    static func expand(_ text: String, links: [Link]) -> String {
        let input = text as NSString
        var output = ""
        var offset = 0
        for link in links {
            let span: NSRange
            if let exact = link.range, NSMaxRange(exact) <= input.length, input.substring(with: exact) == link.label {
                span = exact
            } else {
                let label = link.label.trimmed
                guard !label.isEmpty else { continue }
                span = input.range(of: label, options: [], range: NSRange(location: offset, length: input.length - offset))
            }
            guard span.location != NSNotFound, span.location >= offset else { continue }
            let end = NSMaxRange(span)
            output += input.substring(with: NSRange(location: offset, length: end - offset))
            let suffix = " (\(link.url))" as NSString
            let alreadyExpanded = end + suffix.length <= input.length &&
                input.substring(with:NSRange(location:end,length:suffix.length)) == suffix as String
            if !alreadyExpanded && !input.substring(with: span).contains(link.url) {
                output += " (\(link.url))"
            }
            offset = end
        }
        return output + input.substring(from: offset)
    }

    static func attributed(_ value: NSAttributedString, resolve: (Any) -> String? = { _ in nil }) -> [Link] {
        var links: [Link] = []
        value.enumerateAttributes(in: NSRange(location: 0, length: value.length)) { attributes, range, _ in
            guard let raw = attributes[.link] ?? attributes[NSAttributedString.Key("AXLink")] else { return }
            let destination = (raw as? URL)?.absoluteString ?? (raw as? String) ?? resolve(raw)
            let string = value.string as NSString
            guard let link = Link(string.substring(with: range), destination, range: range) else { return }
            // A style change inside one anchor can split the attribute run.
            if let last = links.last, let previous = last.range, NSMaxRange(previous) == range.location,
               last.url == link.url {
                links.removeLast()
                let combined = NSUnionRange(previous, range)
                links.append(Link(string.substring(with: combined), link.url, range: combined)!)
            } else { links.append(link) }
        }
        return links
    }

    // Parse the fragment without rendering HTML, loading images or fetching URLs.
    static func html(_ data: Data) -> (text: String, links: [Link])? {
        guard !data.isEmpty, data.count <= 4_000_000 else { return nil }
        var fragment = String(decoding: data, as: UTF8.self)
        if let start = fragment.range(of: "<!--StartFragment-->"),
           let end = fragment.range(of: "<!--EndFragment-->", range: start.upperBound..<fragment.endIndex) {
            fragment = String(fragment[start.upperBound..<end.lowerBound])
        }
        let options = HTML_PARSE_NONET.rawValue | HTML_PARSE_NOERROR.rawValue | HTML_PARSE_NOWARNING.rawValue
        guard let doc = htmlReadMemory(fragment, Int32(fragment.utf8.count), nil, "UTF-8", Int32(options)) else { return nil }
        defer { xmlFreeDoc(doc) }
        var links: [Link] = []
        func property(_ node: xmlNodePtr, _ key: String) -> String? {
            guard let value = xmlGetProp(node, key) else { return nil }
            defer { xmlFree(value) }
            return String(cString: value)
        }
        let visible = NSMutableString()
        func visit(_ first: xmlNodePtr?) {
            var cursor = first
            while let node = cursor {
                cursor = node.pointee.next
                if node.pointee.type == XML_TEXT_NODE, let content = node.pointee.content {
                    visible.append(String(cString: content))
                    continue
                }
                guard node.pointee.type == XML_ELEMENT_NODE else { continue }
                let tag = String(cString: node.pointee.name)
                if ["style", "script", "head", "template"].contains(tag) || property(node,"hidden") != nil ||
                    property(node,"aria-hidden") == "true" { continue }
                if tag == "br" { visible.append("\n"); continue }
                let start = visible.length
                let count = links.count
                visit(node.pointee.children)
                if count == links.count, count < 256 {
                    let raw = (tag == "a" ? property(node, "href") : nil)
                        ?? property(node, "data-stringify-link") ?? property(node, "data-url")
                        ?? property(node, "data-stringify-text")
                    let span = NSRange(location: start, length: visible.length - start)
                    if let raw, span.length > 0, let link = Link(visible.substring(with: span), raw, range: span) {
                        links.append(link)
                    }
                }
                if ["p", "div", "li"].contains(tag), visible.length > 0, visible.character(at: visible.length - 1) != 10 {
                    visible.append("\n")
                }
            }
        }
        visit(xmlDocGetRootElement(doc))
        return (visible as String, links)
    }

    // Match the selected fragment as a whole before accepting a differently
    // rendered chip. Never search the rest of the document for a similar title.
    static func aligned(_ text: String, rich: String, links: [Link]) -> [Link] {
        guard !links.isEmpty else { return [] }
        if text.utf16.elementsEqual(rich.utf16) { return links }
        let original = rich as NSString, plain = text as NSString
        var a = 0, b = 0, mapped = [Link]()
        func startsHere(_ piece: String) -> Bool {
            let length = piece.utf16.count
            return length <= plain.length - b &&
                plain.compare(piece,options:.literal,range:NSRange(location:b,length:length)) == .orderedSame
        }
        for link in links {
            guard let range = link.range, range.location >= a, NSMaxRange(range) <= original.length else { return [] }
            let prefix = original.substring(with:NSRange(location:a,length:range.location-a))
            guard startsHere(prefix) else { return [] }
            b += prefix.utf16.count
            let key = URL(string:link.url)?.lastPathComponent ?? ""
            var choices = [link.label, link.url, "\u{fffc}"]
            if key.range(of:#"^[A-Za-z][A-Za-z0-9_]*-[0-9]+$"#,options:.regularExpression) != nil {
                choices.append(key)
            }
            guard let match = choices.first(where:{ !$0.isEmpty && startsHere($0) }),
                  let item = Link(match,link.url,range:NSRange(location:b,length:match.utf16.count)) else { return [] }
            mapped.append(item)
            b += match.utf16.count
            a = NSMaxRange(range)
        }
        return plain.substring(from:b).trimmed == original.substring(from:a).trimmed ? mapped : []
    }

    static func read(_ board: NSPasteboard, matching selected: String? = nil,
                     report: ([Link]) -> Void = { _ in }) -> String? {
        let rtf = board.data(forType: .rtf).flatMap { data -> NSAttributedString? in
            guard data.count <= 4_000_000 else { return nil }
            return NSAttributedString(rtf: data, documentAttributes: nil)
        }
        let fragment = board.data(forType: .html).flatMap(html)
        let plain = board.string(forType: .string) ?? rtf?.string ?? fragment?.text.trimmed
        guard let text = selected ?? plain, !text.trimmed.isEmpty else { return nil }
        func expanded(_ links: [Link]) -> String {
            report(links)
            return expand(text,links:links)
        }
        if let fragment {
            let links = aligned(text,rich:fragment.text,links:fragment.links)
            if !links.isEmpty { return expanded(links) }
            // A chip may be the only HTML anchor, with surrounding prose
            // provided only in the plain representation of this selection.
            if plain == text, fragment.links.count == 1, let link = fragment.links.first,
               fragment.text.trimmed == link.label.trimmed, let url = URL(string:link.url) {
                let key = url.lastPathComponent
                if key.range(of:#"^[A-Za-z][A-Za-z0-9_]*-[0-9]+$"#,options:.regularExpression) != nil,
                   let range = text.range(of:"\\b" + NSRegularExpression.escapedPattern(for:key) + "\\b",options:.regularExpression),
                   text.range(of:key,options:.backwards) == range,
                   let chip = Link(key,link.url,range:NSRange(range,in:text)) { return expanded([chip]) }
                if url.host?.hasSuffix(".slack.com") == true, url.path.hasPrefix("/archives/"),
                   !text.contains(link.url), let chip = Link(text,link.url) { return expanded([chip]) }
            }
        }
        if let rtf {
            let links = aligned(text,rich:rtf.string,links:attributed(rtf))
            if !links.isEmpty { return expanded(links) }
        }
        if selected != nil, let plain, plain != text, let range = plain.range(of: #"https?://[^\s<>]+"#, options: .regularExpression),
           let link = Link("", String(plain[range])) {
            let prefix = String(plain[..<range.lowerBound])
            let suffix = String(plain[range.upperBound...])
            if text.hasPrefix(prefix), text.hasSuffix(suffix), text.count > prefix.count + suffix.count,
               !text.contains(link.url) {
                let name = String(text.dropFirst(prefix.count).dropLast(suffix.count))
                if let chip = Link(name,link.url,range:NSRange(location:prefix.utf16.count,length:name.utf16.count)) {
                    return expanded([chip])
                }
            }
        }
        if plain == text, let raw = board.string(forType: .URL), let link = Link(text, raw) {
            return expanded([link])
        }
        return text
    }

    private static let pattern = try! NSRegularExpression(pattern:#"(?i)https?://[^\s<>"\u0000-\u001F]+"#)

    // Match exact URLs without interpreting the content or making network calls.
    static func destinations(_ text: String, limit: Int = 256, references: [Link] = []) -> [Link] {
        let value = text as NSString
        let known = Set(references.map(\.url))
        var found = [Link]()
        pattern.enumerateMatches(in:text,range:NSRange(location:0,length:value.length)) { match,_,stop in
            guard let match else { return }
            if found.count >= limit { stop.pointee = true; return }
            guard match.range.length <= 8196, let range = Range(match.range,in:text) else { return }
            // Remove only a matching outer delimiter before checking the complete
            // destination. A literal !, ? or even ) may be part of a query.
            let raw = String(text[range])
            let candidate = LinkToken.unwrapped(text,range:range)
            let token: String
            if known.contains(candidate) || candidate.contains("?") || candidate.contains("#") {
                token = candidate
            } else if known.contains(raw) {
                token = raw
            } else {
                token = LinkToken.trim(text,range:range)
            }
            let span = NSRange(location:match.range.location,length:token.utf16.count)
            if let link = Link(token,token,range:span) { found.append(link) }
        }
        return found
    }

    struct Changes {
        var added = [String]()
        var removed = [String]()
        var repeated = [String]()
        var overflow = false
        var summary: String {
            if overflow { return "Too many links to verify. Check the full result." }
            if added.count == 1, removed.isEmpty, repeated.isEmpty {
                let url = added[0]
                return "New link added · " + String(url.prefix(100)) + (url.count > 100 ? "…" : "")
            }
            return "\(added.count) added · \(removed.count) removed · \(repeated.count) repeated"
        }
        var entries: [String] {
            added.map { "Added\n" + $0 } + removed.map { "Removed\n" + $0 } + repeated.map { "Repeated\n" + $0 }
        }
    }

    static func changes(from source: String, to result: String, references: [Link] = []) -> Changes? {
        let originals = destinations(source,limit:257,references:references).map(\.url)
        let returned = destinations(result,limit:257,references:references).map(\.url)
        guard originals.count <= 256, returned.count <= 256 else { return Changes(overflow:true) }
        var before = Dictionary(grouping:originals,by:{$0}).mapValues(\.count)
        var changes = Changes()
        for url in returned {
            if let count = before[url] {
                if count > 0 { before[url] = count - 1 }
                else { changes.repeated.append(url) }
            } else {
                before[url] = 0
                changes.added.append(url)
            }
        }
        for url in originals where before[url,default:0] > 0 {
            before[url,default:0] -= 1
            changes.removed.append(url)
        }
        return changes.added.isEmpty && changes.removed.isEmpty && changes.repeated.isEmpty ? nil : changes
    }

    static func review(_ input: Transform, result: String, notice: String, references: [Link] = []) -> String {
        inspection(input,result:result,notice:notice,references:references).warning
    }

    static func inspection(_ input: Transform, result: String, notice: String, references: [Link]) -> (warning: String, changes: Changes?) {
        guard input.selectedSkill != nil else { return (notice,nil) }
        if let changes = changes(from:input.sourceText,to:result,references:references) { return (changes.summary,changes) }
        let warning = !notice.isEmpty && !SlackLink.inPrompt(input.sourceText).isEmpty ? notice : ""
        return (warning,nil)
    }

    // Only collapse a verified title + destination pair in rich formats.
    // The plain representation always includes the complete URL.
    static func richText(_ text: String, references: [Link]) -> NSAttributedString {
        let result = NSMutableAttributedString(string:text)
        let input = text as NSString
        for link in destinations(text,references:references).reversed() {
            guard let span = link.range, let url = URL(string:link.url) else { continue }
            var target = span
            if NSMaxRange(span) < input.length, input.character(at:NSMaxRange(span)) == 41 {
                for reference in references where reference.url == link.url && !reference.label.isEmpty {
                    let prefix = reference.label + " ("
                    let start = span.location - prefix.utf16.count
                    guard start >= 0, input.substring(with:NSRange(location:start,length:prefix.utf16.count))
                        .caseInsensitiveCompare(prefix) == .orderedSame else { continue }
                    result.deleteCharacters(in:NSRange(location:span.location-2,length:span.length+3))
                    target = NSRange(location:start,length:reference.label.utf16.count)
                    break
                }
            }
            result.addAttribute(.link,value:url,range:target)
        }
        return result
    }

    @discardableResult static func write(_ text: String, to board: NSPasteboard, references: [Link] = []) -> Bool {
        let rich = richText(text,references:references)
        let item = NSPasteboardItem()
        let span = NSRange(location:0,length:rich.length)
        if !attributed(rich).isEmpty {
            if let data = try? rich.data(from:span,documentAttributes:[.documentType:NSAttributedString.DocumentType.rtf]) {
                item.setData(data,forType:.rtf)
            }
            func escape(_ s: String) -> String {
                s.replacingOccurrences(of:"&",with:"&amp;").replacingOccurrences(of:"<",with:"&lt;")
                    .replacingOccurrences(of:">",with:"&gt;").replacingOccurrences(of:"\"",with:"&quot;")
                    .replacingOccurrences(of:"\n",with:"<br>")
            }
            var html = "<meta charset=\"utf-8\"><!--StartFragment-->"
            rich.enumerateAttribute(.link,in:span) { url,r,_ in
                let piece = escape((rich.string as NSString).substring(with:r))
                if let dest = url as? URL { html += "<a href=\"\(escape(dest.absoluteString))\">\(piece)</a>" }
                else { html += piece }
            }
            item.setString(html+"<!--EndFragment-->",forType:.html)
        }
        guard item.setString(text,forType:.string) else { return false }
        board.clearContents()
        return board.writeObjects([item])
    }
}
