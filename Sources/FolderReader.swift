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

    private func index() throws {
        guard !indexed else { return }
        let manager = FileManager.default
        let keys: Set<URLResourceKey> = [.isRegularFileKey, .isDirectoryKey, .isSymbolicLinkKey, .fileSizeKey]
        guard let entries = manager.enumerator(at:root, includingPropertiesForKeys:Array(keys),
            options:[.skipsHiddenFiles, .skipsPackageDescendants]) else { throw Self.unavailable }
        var visited = 0
        for case let url as URL in entries {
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
