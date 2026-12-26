import Foundation

// PromptCast reads writing instructions. Claude Code never loads the plugins or
// executes their hooks, slash commands, scripts or embedded shell expressions.
enum ClaudeSkills {
    static var config: URL {
        if let path = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"], path.hasPrefix("/") {
            return URL(fileURLWithPath:path,isDirectory:true)
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude")
    }

    // Ask only for installed metadata, in an empty directory outside any project.
    // A missing or incompatible plugin inventory must not disable local skills.
    static func discover(run: CodexRun, plugins: Bool = true) throws -> [Skill] {
        var rows = [JSONObject]()
        if plugins && FileManager.default.fileExists(atPath:config.appendingPathComponent("plugins/installed_plugins.json").path) {
            do { rows = try installedPlugins(run:run) }
            catch {
                try run.checkCancellation()
                run.contextNotice = "Claude plugins unavailable. Local skills still work."
            }
        }
        return try catalog(home:FileManager.default.homeDirectoryForCurrentUser,config:config,plugins:rows)
    }

    private static func installedPlugins(run: CodexRun) throws -> [JSONObject] {
        let fm = FileManager.default
        let directory = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at:directory,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        defer { try? fm.removeItem(at:directory) }
        let process = Process(), pipe = Pipe()
        process.executableURL = try Provider.claude.executable()
        process.arguments = ["--safe-mode","plugin","list","--json"]
        process.environment = ClaudeAppClient.claudeEnvironment(ProcessInfo.processInfo.environment)
        process.currentDirectoryURL = directory
        process.standardInput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        process.standardOutput = pipe
        try run.launch(process)
        let timer = DispatchWorkItem { if process.isRunning { process.terminate() } }
        DispatchQueue.global().asyncAfter(deadline:.now()+4,execute:timer)
        defer { timer.cancel() }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0,
              let rows = try JSONSerialization.jsonObject(with:data) as? [JSONObject] else {
            throw DraftError("Claude plugin discovery failed.")
        }
        return rows
    }

    static func catalog(home: URL, config: URL, plugins: [JSONObject]) throws -> [Skill] {
        let fm = FileManager.default
        let settings = config.appendingPathComponent("settings.json")
        var disabled = Set<String>()
        if fm.fileExists(atPath:settings.path) {
            guard let data = try? Data(contentsOf:settings),
                  let json = try? JSONSerialization.jsonObject(with:data,options:.json5Allowed) as? JSONObject else {
                throw DraftError("Couldn’t verify Claude skill preferences.")
            }
            let overrides = json["skillOverrides"] as? JSONObject ?? [:]
            disabled = Set(overrides.compactMap { $0.value as? String == "off" ? $0.key : nil })
        }
        var skills = [Skill](), ids = Set<String>()
        func scan(_ folder: URL, source: String, plugin: Bool = false) throws {
            guard fm.fileExists(atPath:folder.path) else { return }
            let entries = try fm.contentsOfDirectory(at:folder,includingPropertiesForKeys:nil,options:.skipsHiddenFiles)
            for entry in entries {
                let name = entry.lastPathComponent
                let file = folder.appendingPathComponent(name).appendingPathComponent("SKILL.md")
                guard !name.contains(" · "), !name.contains(":"),
                      name.rangeOfCharacter(from:.controlCharacters) == nil,
                      plugin || !disabled.contains(name),
                      let dir = try? entry.resourceValues(forKeys:[.isSymbolicLinkKey,.isDirectoryKey]),
                      dir.isDirectory == true, dir.isSymbolicLink == false,
                      let info = try? file.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey]),
                      info.isRegularFile == true, info.isSymbolicLink == false,
                      let size = info.fileSize, size > 0, size < 256_000,
                      fm.isReadableFile(atPath:file.path), isInvocable(file) else { continue }
                let id = plugin || ids.contains(name) ? name + " · " + source : name
                guard ids.insert(id).inserted else { continue }
                skills.append(Skill(id:id,file:file,managed:true,claudeSource:source))
            }
        }
        try scan(config.appendingPathComponent("skills"),source:"Claude")
        try scan(home.appendingPathComponent(".agents/skills"),source:"Agents")
        let cache = config.appendingPathComponent("plugins/cache").resolvingSymlinksInPath()
        for row in plugins {
            guard row["scope"] as? String == "user", row["enabled"] as? Bool == true,
                  (row["errors"] as? [Any] ?? []).isEmpty,
                  let id = row["id"] as? String, id.range(of:#"^[\w.-]+@[\w.-]+$"#,options:.regularExpression) != nil,
                  let path = row["installPath"] as? String, path.hasPrefix("/") else { continue }
            let root = URL(fileURLWithPath:path).resolvingSymlinksInPath()
            let components = id.components(separatedBy:"@")
            let base = cache.appendingPathComponent(components[1]).appendingPathComponent(components[0])
            guard root.deletingLastPathComponent().path == base.path else { continue }
            let folder = root.appendingPathComponent("skills")
            guard folder.resolvingSymlinksInPath().path == folder.path else { continue }
            let manifest = root.appendingPathComponent(".claude-plugin/plugin.json")
            if fm.fileExists(atPath:manifest.path) {
                guard manifest.resolvingSymlinksInPath().path == manifest.path,
                      let data = try? Data(contentsOf:manifest),
                      let json = try? JSONSerialization.jsonObject(with:data) as? JSONObject,
                      json["skills"] == nil else { continue }
            }
            // A broken plugin should not prevent local writing.
            try? scan(folder,source:id,plugin:true)
        }
        return skills.sorted { $0.id < $1.id }
    }

    private static func isInvocable(_ url: URL) -> Bool {
        guard let file = try? FileHandle(forReadingFrom:url) else { return false }
        defer { try? file.close() }
        guard let bytes = try? file.read(upToCount:8192) else { return false }
        let header = String(decoding:bytes,as:UTF8.self).replacingOccurrences(of:"\r\n",with:"\n")
        guard header.hasPrefix("---\n") else { return true }
        let fields = header.components(separatedBy:"\n---").first ?? ""
        return fields.range(of:#"(?im)^user-invocable\s*:\s*['"]?false\b"#,options:.regularExpression) == nil
    }
}

// Only a leading invocation can propose a file. A mention in quoted material,
// a link, or a screenshot never grants access. Approval belongs to one draft.
struct ClaudePrompt {
    enum Choice: Equatable { case file(URL), textOnly }
    let name: String
    let matches: [Skill]

    init?(_ text: String, skills: [Skill], catalogPending: Bool = false) {
        let start = String(text.prefix(512)).trimmed
        let range = NSRange(start.startIndex...,in:start)
        // Match a displayed title only when the user explicitly says “skill”.
        // $name and /name always delimit a single identifier.
        let title = Self.byTitle.firstMatch(in:start,range:range)
        let command = Self.byName.firstMatch(in:start,range:range)
        guard let match = title ?? command, let span = Range(match.range(at:1),in:start) else { return nil }
        let token = String(start[span])
        let qualified = token.lowercased().components(separatedBy:":")
        let leaf = qualified.last ?? ""
        let candidates = skills.filter { skill in
            guard let source = skill.claudeSource?.lowercased() else { return false }
            let folder = skill.file.deletingLastPathComponent().lastPathComponent.lowercased()
            let display = folder.replacingOccurrences(of:"-",with:" ").replacingOccurrences(of:"_",with:" ")
            guard folder == leaf || (title != nil && display == leaf) else { return false }
            guard qualified.count > 1 else { return true }
            return source == qualified[0] || source.components(separatedBy:"@").first == qualified[0]
        }
        // Until discovery finishes, even "Use brief" could be a named skill.
        // Offer Skip instead of silently treating it as an ordinary question.
        let prefix = start[..<span.lowerBound].last
        guard prefix == "$" || prefix == "/" || title != nil || catalogPending || !candidates.isEmpty else { return nil }
        name = token
        matches = candidates
    }

    private static let verb = #"(?i)^(?:use|apply|run)\s+(?:(?:my|the)\s+)?"#
    private static let byTitle = try! NSRegularExpression(
        pattern:verb + #"([\w.-]+(?: +[\w.-]+){0,5}?) +skill\b"#)
    private static let byName = try! NSRegularExpression(
        pattern:#"(?i)^(?:(?:use|apply|run)\s+(?:(?:my|the)\s+)?[$/]?|[$/])"# +
            #"((?:[\w.-]+(?:@[\w.-]+)?:)?[\p{L}_][\w.-]*?)(?=\s|[,:!?]|\.(?:\s|$)|$)"#)

    func resolve(_ choice: Choice?) throws -> Skill? {
        if choice == .textOnly { return nil }
        guard case .file(let file) = choice, let skill = matches.first(where:{ $0.file == file }) else {
            throw DraftError(matches.isEmpty ? "Skill unavailable. Choose text only or another action." :
                                 "Choose a skill source or text only before running.")
        }
        return skill
    }
}
