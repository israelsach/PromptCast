import Foundation

enum Commands {
    static func title(_ id: String, prompt: String = Provider.current.ask) -> String {
        if id == Transform.asPrompt { return prompt }
        let parts = id.components(separatedBy:" · ")
        let label = (parts.first ?? id).split(whereSeparator: { $0 == "-" || $0 == "_" })
            .map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
        return ([label] + parts.dropFirst()).joined(separator:" · ")
    }

    static func sourceLabel(_ id: String, among skills: [Skill] = []) -> String {
        if id == Transform.asPrompt { return "Prompt" }
        if let source = skills.first(where:{ $0.id == id })?.claudeSource { return source }
        let parts = id.components(separatedBy:" · ")
        guard parts.count > 1 else { return "Personal" }
        let source = parts.dropFirst().joined(separator:" · ")
        if source == "project" { return "Project" }
        guard let split = source.lastIndex(of:"@") else { return source }
        let marketplace = String(source[source.index(after:split)...])
        let label: String
        switch marketplace {
        case "openai-primary-runtime": label = "OpenAI"
        case "openai-bundled": label = "OpenAI Bundled"
        case "claude-cowork": label = "Claude Cowork"
        default: return source
        }
        // Keep full IDs for two plugins offering the same skill from one marketplace.
        let duplicate = skills.contains {
            $0.id != id && $0.id.hasPrefix(parts[0] + " · ") && $0.id.hasSuffix("@" + marketplace)
        }
        return duplicate ? source : label
    }

    static func matches(_ skills: [Skill], _ query: String) -> [String] {
        let ids = skills.map(\.id)
        let pinned = [Transform.asPrompt, "text-refinement", "slack-message-composer", "user-story-refiner"]
        let ordered = pinned.filter { $0 == Transform.asPrompt || ids.contains($0) } + ids.filter { !pinned.contains($0) }
        let terms = query.lowercased().split(whereSeparator: \.isWhitespace)
        if terms.isEmpty { return ordered }
        return ordered.filter { id in
            let aliases = id == Transform.asPrompt ? " use selection as prompt" : ""
            let haystack = (id + " " + title(id) + " " + sourceLabel(id,among:skills) + aliases).lowercased()
            return terms.allSatisfy { haystack.contains($0) }
        }
    }

    static func step(_ mode: String, by delta: Int, in rows: [String]) -> String? {
        guard !rows.isEmpty else { return nil }
        guard let index = rows.firstIndex(of: mode) else { return delta < 0 ? rows.last : rows.first }
        return rows[(index + delta + rows.count) % rows.count]
    }
}

// The picker and editor share display metadata only. Keep at most one folder
// per provider. Execution always discovers enabled skills again and reads the file.
final class SkillCatalog {
    typealias Lookup = (Provider, URL?, CodexRun) throws -> [Skill]
    typealias Reply = (Result<[Skill],Error>, String) -> Void
    static let shared = SkillCatalog { provider, folder, task in
        if provider == .claude { return try ClaudeSkills.discover(run:task) }
        return try ContextServer.discover(folder:folder, run:task).skills
    }

    private final class Entry {
        let folder: URL?
        var snapshot: [Skill]?
        var updated = ContinuousClock.now
        var task: CodexRun?
        var waiting = [UUID:Reply]()
        init(_ folder: URL?) { self.folder = folder }
    }

    // All state belongs to the main run loop, including modal Services panels.
    private var entries = [Provider:Entry]()
    private let now: () -> ContinuousClock.Instant
    private let lookup: Lookup

    init(now: @escaping () -> ContinuousClock.Instant = { .now },
         lookup: @escaping Lookup) {
        self.now = now
        self.lookup = lookup
    }

    func invalidate(_ provider: Provider, _ folder: URL?) {
        guard let entry = entries[provider], entry.folder == folder else { return }
        entry.snapshot = nil
        if entry.waiting.isEmpty {
            entry.task?.cancel()
            entry.task = nil
            entries[provider] = nil
        }
    }

    func load(_ provider: Provider, _ folder: URL?, requiring id: String?, reply: @escaping Reply) -> (() -> Void)? {
        if let previous = entries[provider], previous.folder != folder {
            invalidate(provider,previous.folder)
            entries[provider] = nil
        }
        let entry = entries[provider] ?? Entry(folder)
        entries[provider] = entry
        let age = entry.updated.duration(to:now())
        if let snapshot = entry.snapshot, age < .seconds(30 * 60),
           id == nil || snapshot.contains(where:{ $0.id == id }) {
            // Never change a highlighted row or a confirmed source under the user.
            // Older lists refresh silently for the next opening.
            if age >= .seconds(60) { discover(provider,entry) }
            reply(.success(snapshot),"")
            return nil
        }
        entry.snapshot = nil
        let token = UUID()
        entry.waiting[token] = reply
        discover(provider,entry)
        return { [weak entry] in
            guard let entry, entry.waiting.removeValue(forKey:token) != nil else { return }
            if entry.waiting.isEmpty {
                entry.task?.cancel()
                entry.task = nil
            }
        }
    }

    private func discover(_ provider: Provider, _ entry: Entry) {
        guard entry.task == nil else { return }
        let task = CodexRun(provider:provider), lookup = self.lookup, folder = entry.folder
        entry.task = task
        DispatchQueue.global(qos:.userInitiated).async {
            let result = Result { try lookup(provider,folder,task) }
            RunLoop.main.perform(inModes:[.default,.modalPanel]) { [weak self] in
                guard let self, entry.task === task else { return }
                entry.task = nil
                entry.snapshot = nil
                if case .success(let skills) = result, !skills.isEmpty, task.contextNotice.isEmpty {
                    entry.snapshot = skills.map { Skill(id:$0.id,file:$0.file,managed:$0.managed,claudeSource:$0.claudeSource) }
                    entry.updated = self.now()
                }
                let replies = entry.waiting.values
                entry.waiting.removeAll()
                for reply in replies { reply(result,task.contextNotice) }
            }
        }
    }
}

// One subscription per window. Closing one must not cancel another's lookup.
final class SkillLoader {
    enum Phase { case loading, ready, failed }
    private(set) var notice = ""
    private var unsubscribe: (() -> Void)?
    private let catalog: SkillCatalog
    private var context: (Provider,URL?)?
    var hasContext: Bool { context != nil }

    init(catalog: SkillCatalog = .shared) { self.catalog = catalog }
    convenience init(lookup: @escaping SkillCatalog.Lookup) { self.init(catalog:SkillCatalog(lookup:lookup)) }

    func matches(_ provider: Provider, _ folder: URL?) -> Bool {
        context?.0 == provider && context?.1 == folder
    }

    func invalidate() {
        if let (provider,folder) = context { catalog.invalidate(provider,folder) }
    }

    func cancel() {
        unsubscribe?()
        unsubscribe = nil
        context = nil
        notice = ""
    }

    func load(_ provider: Provider, _ folder: URL?, requiring id: String? = nil,
              completion: @escaping (Result<[Skill],Error>) -> Void) {
        cancel()
        context = (provider,folder)
        unsubscribe = catalog.load(provider,folder,requiring:id) { [weak self] outcome, notice in
            guard let self, self.matches(provider,folder) else { return }
            self.notice = notice
            completion(outcome)
        }
    }
}
