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
        let pinned = ["text-refinement", Transform.asPrompt, "slack-message-composer", "user-story-refiner"]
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

// Owned by a single editor or picker. No skill inventory survives a context change.
final class SkillLoader {
    enum Phase { case loading, ready, failed }
    typealias Lookup = (Provider, URL?, CodexRun) throws -> [Skill]
    private(set) var notice = ""
    private var pending: CodexRun?
    private let lookup: Lookup
    private var context: (Provider,URL?)?

    init(lookup: @escaping Lookup = { provider, folder, task in
        if provider == .claude { return try ClaudeSkills.discover(run:task) }
        return try ContextServer.discover(folder:folder, run:task).skills
    }) { self.lookup = lookup }

    func matches(_ provider: Provider, _ folder: URL?) -> Bool {
        context?.0 == provider && context?.1 == folder
    }

    func cancel() {
        pending?.cancel()
        pending = nil
        context = nil
        notice = ""
    }

    func load(_ provider: Provider, _ folder: URL?, completion: @escaping (Result<[Skill],Error>) -> Void) {
        cancel()
        context = (provider,folder)
        let task = CodexRun(), lookup = self.lookup
        pending = task
        DispatchQueue.global(qos:.userInitiated).async { [weak self] in
            let outcome = Result { try lookup(provider,folder,task) }
            RunLoop.main.perform(inModes:[.default,.modalPanel]) { [weak self] in
                guard let self, self.pending === task else { return }
                self.pending = nil
                self.notice = task.contextNotice
                completion(outcome)
            }
        }
    }

    static func initialMode(_ skills: [Skill], choice: String) -> String {
        if choice == Transform.asPrompt || skills.contains(where:{ $0.id == choice }) { return choice }
        return skills.contains(where:{ $0.id == "text-refinement" }) ? "text-refinement" : Transform.asPrompt
    }
}
