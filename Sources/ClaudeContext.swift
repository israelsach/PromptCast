import Foundation

// Only an explicitly reviewed snapshot enters the writer. Never give the CLI
// a project working directory, a file handle or a tool that can read more.
struct ClaudeSource: Identifiable, Equatable {
    enum Kind: String { case personal, project, excerpt, app }
    let kind: Kind
    let path: String
    let text: String
    var link: ClaudeAppLink? = nil
    var id: String { kind.rawValue + "/" + path }
    var label: String {
        switch kind {
        case .personal: return "Personal CLAUDE.md"
        case .project: return "Project CLAUDE.md"
        case .excerpt, .app: return path
        }
    }
    var payload: [String:String] { ["kind":kind.rawValue,"source":label,"text":text] }
}

struct ClaudeScope: Equatable {
    static let folderKey = "PromptCastClaudeFolder"
    static let guidanceKey = "PromptCastClaudeGuidance"
    let folder: URL?
    let personal: Bool
    let links: [ClaudeAppLink]

    init?(folderPath: String, personal: Bool, links: [ClaudeAppLink] = []) {
        guard personal || !folderPath.isEmpty || !links.isEmpty else { return nil }
        self.links = links
        self.folder = folderPath.isEmpty ? nil : URL(fileURLWithPath:folderPath,isDirectory:true)
        self.personal = personal
    }

    struct Preview {
        var sources = [ClaudeSource]()
        var notices = [String]()
    }

    struct ReviewSelection {
        static let limit = 3
        var preview = Preview()
        private(set) var checked = Set<String>()
        private var firstSearch = true
        var approved: [ClaudeSource] { preview.sources.filter { checked.contains($0.id) } }

        mutating func attach(_ source: ClaudeSource) {
            guard source.kind == .app, source.link != nil else { return }
            checked.remove(source.id)
            preview.sources.removeAll { $0.id == source.id }
            preview.sources.insert(source,at:0)
        }

        mutating func update(_ local: Preview) {
            var next = local
            next.sources.insert(contentsOf:preview.sources.filter { $0.kind == .app },at:0)
            // Respect an unchecked personal file on subsequent searches. Never
            // carry approval over to a changed excerpt with the same filename.
            let prior = approved
            checked = Set(next.sources.filter { source in
                firstSearch ? source.kind == .personal : prior.contains(source)
            }.map(\.id))
            firstSearch = false
            preview = next
        }

        mutating func set(_ file: ClaudeSource, included: Bool) {
            if !included { checked.remove(file.id) }
            else if checked.count < Self.limit && preview.sources.contains(file) { checked.insert(file.id) }
        }
    }

    func preview(query: String, automatic: Bool, config: URL = ClaudeSkills.config,
                 check: () throws -> Void = {}) throws -> Preview {
        var result = Preview()
        func guidance(_ root: URL, kind: ClaudeSource.Kind) {
            let file = root.appendingPathComponent("CLAUDE.md")
            let item = kind == .personal ? "Personal" : "Project"
            if kind == .project && !FileManager.default.fileExists(atPath:file.path) { return }
            guard let info = try? file.resourceValues(forKeys:[.isSymbolicLinkKey,.isRegularFileKey,.fileSizeKey]),
                  info.isRegularFile == true, info.isSymbolicLink == false,
                  let size = info.fileSize, size <= 32_000,
                  let text = try? String(contentsOf:file,encoding:.utf8),
                  !text.trimmed.isEmpty, !text.contains("\0"), text.utf8.count <= 32_000 else {
                result.notices.append(item + " CLAUDE.md missing, unreadable or over 32 KB.")
                return
            }
            result.sources.append(ClaudeSource(kind:kind,path:"CLAUDE.md",text:text))
        }
        try check()
        if personal { guidance(config,kind:.personal) }
        guard let folder else { return result }
        do {
            let root = folder.standardizedFileURL
            // The chooser stores a resolved path. Do not follow a replacement link.
            guard root.path == root.resolvingSymlinksInPath().path else { throw DraftError("Folder changed.") }
            let home = FileManager.default.homeDirectoryForCurrentUser
            let codex = ProcessInfo.processInfo.environment["CODEX_HOME"].map { URL(fileURLWithPath:$0) }
                ?? home.appendingPathComponent(".codex")
            let privateRoots = [config,home.appendingPathComponent(".claude"),codex,home.appendingPathComponent(".codex")]
            guard !privateRoots.contains(where:{ root.pathComponents.starts(with:$0.resolvingSymlinksInPath().pathComponents) }) else {
                result.notices.append("Choose a project outside your assistant settings and history folders.")
                return result
            }
            let reader = try FolderReader(root)
            guidance(root,kind:.project)
            let hits = try reader.excerpts(query,automatic:automatic,check:check)
            if hits.sources.isEmpty { result.notices.append("No matching files. Try a filename or keyword.") }
            result.sources += hits.sources
            if hits.partial { result.notices.append("Partial search. Try a narrower folder or filename.") }
        } catch {
            try check()
            result.notices.append("Folder unavailable. Go back to choose it again.")
        }
        return result
    }
}

struct ClaudeReview {
    let scope: ClaudeScope
    let input: Transform
    var query: String { input.sourceText }
}
