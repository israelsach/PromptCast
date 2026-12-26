import Foundation

// Strip prose around a candidate, never punctuation inside its path or query.
// Both the app picker and the rewrite guard must see the same quoted URL.
enum LinkToken {
    private static let pairs: [Character:Character] = ["“":"”", "‘":"’", "'":"'", "`":"`", "«":"»"]
    private static let appPattern = try! NSRegularExpression(
        pattern:#"(?<![\w:/?=&.%-])https://(?:github\.com|docs\.google\.com|[a-zA-Z0-9-]+\.slack\.com)/[^\s<>"()\]]+"#)

    // An outer quote or Markdown wrapper has a definite closing character.
    // Keep punctuation inside it intact. App reads still use the stricter parser below.
    static func unwrapped(_ text: String, range: Range<String.Index>) -> String {
        var token = text[range]
        var before = range.lowerBound
        while before > text.startIndex {
            let index = text.index(before:before)
            let opening = text[index]
            let closer = pairs[opening] ?? ["(":")", "[":"]", "{":"}"][opening]
            guard let closer else { break }
            var end = token
            while let last = end.last, last != closer, ".,;:!?".contains(last) { end = end.dropLast() }
            guard end.last == closer else { break }
            token = end.dropLast()
            before = index
        }
        return String(token)
    }

    static func trim(_ text: String, range: Range<String.Index>) -> String {
        var token = String(text[range])
        var balance = token.reduce(0) { $0 + ($1 == "(" ? 1 : $1 == ")" ? -1 : 0) }
        var before = range.lowerBound
        while let last = token.last {
            if last == ")" && balance < 0 { balance += 1 }
            else if !".,;:!?]}".contains(last) {
                guard before > text.startIndex else { break }
                let index = text.index(before:before)
                guard pairs[text[index]] == last else { break }
                before = index
            }
            token.removeLast()
        }
        return token
    }

    // Extraction grants no access. Callers still validate the full host,
    // path, item identity and account before any read.
    static func appCandidates(in text: String, visit: (String) -> Bool) {
        guard text.utf8.count < 256_000, text.contains("https://") else { return }
        for match in appPattern.matches(in:text,range:NSRange(text.startIndex...,in:text)) {
            guard match.range.length <= 2048, let range = Range(match.range,in:text) else { continue }
            let token = trim(text,range:range)
            guard !token.contains(where:{ "“”‘’«»`".contains($0) }) else { continue }
            if !visit(token) { break }
        }
    }
}
