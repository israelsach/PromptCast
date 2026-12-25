import AppKit
import PDFKit

final class FolderReader {
    private let root: URL
    private var files = [String:URL]()
    private var indexed = false
    private var limited = false
    var name: String { root.lastPathComponent }
    private static let skip = Set(["node_modules","vendor","deriveddata","build","dist","target","__pycache__","pods","coverage"])
    private static let types = Set("md mdx markdown txt rst org csv tsv json jsonl yaml yml xml html htm css scss sql graphql toml ini swift m mm h cpp hpp c cs py js jsx ts tsx java kt go rs rb php scala vue svelte sh zsh bash proto gradle rtf pdf".split(separator:" ").map(String.init))
    private static let unavailable = DraftError("Can’t read the selected folder. Choose another folder or clear it and try again.")

    init(_ url: URL) throws {
        guard url.isFileURL else { throw Self.unavailable }
        root = url.standardizedFileURL.resolvingSymlinksInPath()
        let info = try? root.resourceValues(forKeys:[.isDirectoryKey, .isReadableKey])
        guard info?.isDirectory == true, info?.isReadable == true else { throw Self.unavailable }
    }

    private func index(check: () throws -> Void = {}) throws {
        guard !indexed else { return }
        let manager = FileManager.default
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey]
        guard let entries = manager.enumerator(at:root, includingPropertiesForKeys:Array(keys),
            options:[.skipsHiddenFiles, .skipsPackageDescendants]) else { throw Self.unavailable }
        var visited = 0
        for case let url as URL in entries {
            if visited % 64 == 0 { try check() }
            visited += 1
            if visited > 30000 || files.count >= 10000 { limited = true; break }
            guard let info = try? url.resourceValues(forKeys:keys), info.isSymbolicLink != true else {
                continue
            }
            let leaf = url.lastPathComponent.lowercased()
            if info.isDirectory == true {
                if Self.skip.contains(leaf) { entries.skipDescendants() }
                continue
            }
            guard info.isRegularFile == true, Self.types.contains(url.pathExtension.lowercased()),
                  !["credential","secret","password","private_key","private-key","id_rsa","token.json","service-account"].contains(where:leaf.contains),
                  let size = info.fileSize, size <= 4_000_000 else { continue }
            // FileManager can enumerate /var through /private/var on macOS.
            let relative = url.pathComponents.suffix(entries.level).joined(separator:"/")
            files[relative] = url
        }
        indexed = true
    }

    private func content(_ path: String) throws -> String {
        guard let file = files[path], file.resolvingSymlinksInPath().pathComponents.starts(with:root.pathComponents),
              let values = try? file.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey]),
              values.isRegularFile == true, values.isSymbolicLink != true,
              let size = values.fileSize, size <= 4_000_000 else { throw Self.unavailable }
        let data = try Data(contentsOf:file)
        switch file.pathExtension.lowercased() {
        case "pdf":
            guard let text = PDFDocument(data:data)?.string else { throw Self.unavailable }
            return text
        case "rtf":
            guard let text = NSAttributedString(rtf:data,documentAttributes:nil)?.string else { throw Self.unavailable }
            return text
        default:
            guard !data.contains(0), let text = String(data:data,encoding:.utf8) else { throw Self.unavailable }
            return text
        }
    }

    func search(_ query: String) throws -> String {
        try index()
        let needle = query.trimmed
        let paths = files.keys.sorted()
        var hits = paths.filter { needle.isEmpty || $0.localizedCaseInsensitiveContains(needle) }
        var partial = limited || hits.count > 150
        var bytes = 0
        if !needle.isEmpty && hits.count < 150 {
            for path in paths where !path.localizedCaseInsensitiveContains(needle) {
                if bytes > 32_000_000 || hits.count >= 150 { partial = true; break }
                guard let text = try? content(path) else { continue }
                bytes += text.utf8.count
                if let match = text.range(of:needle,options:.caseInsensitive) {
                    hits.append(path + " — " + String(text[match.lowerBound...].prefix(150)))
                }
            }
        }
        return hits.prefix(150).joined(separator:"\n") + (partial ? "\n[Partial results. Try a narrower folder or filename.]" : (hits.isEmpty ? "No matches." : ""))
    }

    func read(_ path: String, offset: Int) throws -> String {
        try index()
        guard offset >= 0, offset <= 8_000_000 else { throw Self.unavailable }
        let text = try content(path)
        let piece = text.dropFirst(offset).prefix(24000)
        return String(piece) + (piece.endIndex < text.endIndex ? "\n[More at offset \(offset + piece.count)]" : "")
    }
}

extension FolderReader {
    // Local keyword search for the Claude review screen. The existing folder
    // index and content checks are also used by Codex's read-only tools.
    func excerpts(_ query: String, automatic: Bool, check: () throws -> Void) throws
        -> (sources: [ClaudeSource], partial: Bool) {
        let ignored = Set("the and for from this that with about what when where how why who can could should would our are does please tell give summarize explain file folder use using project selected read show find write draft skill text".split(separator:" ").map(String.init))
        var seen = Set<String>()
        let words = query.prefix(4096).lowercased().split { !$0.isLetter && !$0.isNumber && !"_-.".contains($0) }
            .map { String($0).trimmingCharacters(in:CharacterSet(charactersIn:"._-")) }
            .filter { !$0.isEmpty && $0.count <= 128 && (!automatic || ($0.count >= 2 && !ignored.contains($0))) && seen.insert($0).inserted }
        let terms = Array(words.prefix(10))
        guard !terms.isEmpty else { return ([],false) }
        try index(check:check)
        var candidates = [(path:String,score:Int)]()
        for path in files.keys {
            let components = path.lowercased().components(separatedBy:"/")
            guard let leaf = components.last, !["claude.md","claude.local.md","agents.md","agents.override.md","skill.md"].contains(leaf),
                  !components.contains(where:{ $0.hasPrefix(".") || ["credentials","secrets","chats","sessions","logs"].contains($0) }),
                  path.rangeOfCharacter(from:.controlCharacters) == nil else { continue }
            let score = terms.reduce(0) { sum, term in
                sum + (leaf == term ? 100 : leaf.contains(term) ? 5 : 0)
            }
            candidates.append((path,score))
        }
        candidates.sort { $0.score == $1.score ? $0.path < $1.path : $0.score > $1.score }
        var ranked = [(score:Int,source:ClaudeSource)]()
        var remaining = 32_000_000, partial = limited
        for (index, candidate) in candidates.enumerated() {
            try check()
            if index >= 500 || remaining <= 0 { partial = true; break }
            guard let text = try? content(candidate.path), !text.isEmpty else { continue }
            remaining -= text.utf8.count
            var score = candidate.score, first: String.Index?
            for term in terms {
                if let hit = text.range(of:term,options:.caseInsensitive) {
                    score += 1
                    if first == nil { first = hit.lowerBound }
                }
            }
            guard score > 0 else { continue }
            let start = text.index(first ?? text.startIndex,offsetBy:-500,limitedBy:text.startIndex) ?? text.startIndex
            let slice = text[start...].prefix(3000)
            let excerpt = (start == text.startIndex ? "" : "…") + String(slice) + (slice.endIndex == text.endIndex ? "" : "…")
            guard !excerpt.trimmed.isEmpty else { continue }
            ranked.append((score,ClaudeSource(kind:.excerpt,path:candidate.path,text:excerpt)))
        }
        ranked.sort { $0.score == $1.score ? $0.source.path < $1.source.path : $0.score > $1.score }
        return (ranked.prefix(8).map(\.source), partial || ranked.count > 8)
    }
}
