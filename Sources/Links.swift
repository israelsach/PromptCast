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
            if !input.substring(with: span).contains(link.url) {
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
                if ["style", "script", "head", "template"].contains(tag) { continue }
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

    static func read(_ board: NSPasteboard, matching selected: String? = nil) -> String? {
        let rtf = board.data(forType: .rtf).flatMap { data -> NSAttributedString? in
            guard data.count <= 4_000_000 else { return nil }
            return NSAttributedString(rtf: data, documentAttributes: nil)
        }
        let fragment = board.data(forType: .html).flatMap(html)
        let plain = board.string(forType: .string) ?? rtf?.string ?? fragment?.text.trimmed
        guard let text = selected ?? plain, !text.trimmed.isEmpty else { return nil }
        if let fragment {
            var result = expand(text, links: fragment.links)
            // Slack can use different names for a message in the chip and in
            // the HTML anchor. Limit this fallback to the matching selection.
            if plain == text {
                for link in fragment.links where !result.contains(link.url) {
                    guard let url = URL(string: link.url), url.host?.hasSuffix(".slack.com") == true,
                          url.path.hasPrefix("/archives/") else { continue }
                    result += " (\(link.url))"
                }
            }
            if result != text { return result }
        }
        if let rtf {
            let result = expand(text, links: attributed(rtf))
            if result != text { return result }
        }
        // Slack may copy a permalink in place of the displayed chip label.
        // Accept only the URL substitution, never unrelated clipboard prose.
        if selected != nil, let plain, plain != text, let range = plain.range(of: #"https?://[^\s<>]+"#, options: .regularExpression),
           let link = Link("", String(plain[range])) {
            let prefix = String(plain[..<range.lowerBound])
            let suffix = String(plain[range.upperBound...])
            if text.hasPrefix(prefix), text.hasSuffix(suffix), text.count > prefix.count + suffix.count,
               !text.contains(link.url) {
                return String(text.dropLast(suffix.count)) + " (\(link.url))" + suffix
            }
        }
        if let raw = board.string(forType: .URL), let link = Link(text, raw) {
            return expand(text, links: [link])
        }
        return text
    }
}
