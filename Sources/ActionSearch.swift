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
            let haystack = (id + " " + title(id) + " " + sourceLabel(id) + aliases).lowercased()
            return terms.allSatisfy { haystack.contains($0) }
        }
    }

    static func step(_ mode: String, by delta: Int, in rows: [String]) -> String? {
        guard !rows.isEmpty else { return nil }
        let index = rows.firstIndex(of: mode) ?? 0
        return rows[(index + delta + rows.count) % rows.count]
    }
}
