import Foundation

@main struct ClaudeSkillsTest {
    static func main() throws {
        let fm = FileManager.default
        let home = fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        defer { try? fm.removeItem(at:home) }
        let config = home.appendingPathComponent(".claude")
        @discardableResult func fixture(_ path: String, _ body: String) throws -> URL {
            let file = home.appendingPathComponent(path)
            try fm.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true)
            try body.write(to:file,atomically:true,encoding:.utf8)
            return file
        }
        let claude = try fixture(".claude/skills/brief/SKILL.md","ALPHA\nExample: a → 1")
        let agents = try fixture(".agents/skills/brief/SKILL.md","BETA")
        let personal = try fixture(".agents/skills/text-refinement/SKILL.md","GAMMA")
        try fixture(".claude/skills/hidden/SKILL.md","---\nuser-invocable: false\n---\nHidden")
        try fixture(".claude/skills/off/SKILL.md","OFF")
        try fixture(".claude/settings.json",#"{"skillOverrides":{"off":"off"}}"#)
        try fixture(".claude/skills/empty/SKILL.md","")
        try fixture(".claude/commands/legacy.md","legacy")
        try fixture(".claude/skills/linked/other","placeholder")
        try fm.createSymbolicLink(at:config.appendingPathComponent("skills/linked/SKILL.md"),withDestinationURL:agents)
        var plugins = [JSONObject]()
        for name in ["one","two","off","broken","project","custom"] {
            let prefix = ".claude/plugins/cache/examples/" + name + "/1.0"
            try fixture(prefix + "/skills/brief/SKILL.md",name + " plugin")
            if name == "custom" { try fixture(prefix + "/.claude-plugin/plugin.json",#"{"skills":"./other"}"#) }
            plugins.append(["id":name + "@examples","enabled":name != "off","scope":name == "project" ? "project" : "user",
                            "errors":name == "broken" ? ["error"] : [],"installPath":home.appendingPathComponent(prefix).path])
        }
        plugins.append(["id":"outside@examples","enabled":true,"scope":"user","installPath":config.path])
        let skills = try ClaudeSkills.catalog(home:home,config:config,plugins:plugins)
        precondition(skills.map(\.id) == ["brief","brief · Agents","brief · one@examples","brief · two@examples","text-refinement"])
        precondition(Commands.sourceLabel("brief",among:skills) == "Claude")
        precondition(Commands.matches(skills,"brief agents") == ["brief · Agents"])
        precondition(skills.first?.file == claude && skills.last?.file == personal)
        print("PASS • Claude and shared skills, duplicate plugin names, disabled, hidden, broken and out-of-scope entries.")

        func ask(_ text: String, _ choice: ClaudePrompt.Choice? = nil) throws -> Transform {
            try Transform.selection(text,mode:Transform.asPrompt,skills:skills,provider:.claude,choice:choice)
        }
        func payload(_ input: Transform) throws -> [String:String] {
            let data = try input.request()
            let request = String(decoding:data,as:UTF8.self)
            precondition(!request.contains("skill_read") && request.contains("Never call tools"))
            precondition(!request.contains(home.path))
            return try JSONSerialization.jsonObject(with:data[data.firstIndex(of:123)!...]) as! [String:String]
        }
        for text in ["Ship Friday?", "Use bullets for this", "Quote $brief", "$100 per month", "/tmp/path", "https://sample.example/$brief"] {
            let json = try payload(ask(text))
            precondition(json == ["userPrompt":text])
        }
        for text in ["$brief summarize", "/brief: summarize", "Use brief for Friday", "Use my brief skill to summarize"] {
            precondition(ClaudePrompt(text,skills:skills)?.matches.count == 4)
            precondition((try? ask(text)) == nil && (try? ask(text,.file(personal))) == nil)
            let input = try ask(text,.file(agents))
            let json = try payload(input)
            precondition(input.selectedSkill?.file == agents && json == ["userPrompt":text,"instructions":"BETA"])
            let skip = try payload(ask(text,.textOnly))
            precondition(skip == ["userPrompt":text])
        }
        let natural = try ask("Use my Text Refinement skill to improve this.",.file(personal))
        precondition(natural.selectedSkill?.file == personal)
        let named = try ask("Use $claude:brief for Friday",.file(claude))
        let bytes = try payload(named)
        precondition(bytes["instructions"] == "ALPHA\nExample: a → 1")
        precondition((try? ask("$claude:brief test",.file(agents))) == nil)
        precondition((try? ask("$missing explain")) == nil)
        let plugin = skills.first { $0.claudeSource == "one@examples" }!
        let pluginInput = try ask("/one:brief summarize",.file(plugin.file))
        precondition((try? payload(pluginInput)["instructions"]) == "one plugin")
        let local = try ClaudeSkills.catalog(home:home,config:config,plugins:[])
        do { try WritingProfile(skills:local).validate(pluginInput); fatalError("Plugin removed") } catch is DraftError {}
        let quoted = try Transform.selection("$brief is quoted",mode:"text-refinement",skills:skills,provider:.claude)
        let fields = try payload(quoted)
        precondition(fields == ["sourceText":"$brief is quoted","instructions":"GAMMA"])
        let codex = try Transform.selection("$brief is a prompt",mode:Transform.asPrompt,skills:skills)
        let codexRequest = String(decoding:try codex.request(context:true),as:UTF8.self)
        precondition(codexRequest.contains("skill_read") && !codexRequest.contains("ALPHA"))
        try fm.removeItem(at:claude)
        let refreshed = try ClaudeSkills.catalog(home:home,config:config,plugins:[])
        do { try WritingProfile(skills:refreshed).validate(named); fatalError("Wrong same-name fallback") } catch is DraftError {}
        print("PASS • Claude Ask, confirmed named skill, text only, stale approval, exact instructions, explicit skill and Codex isolation.")
    }
}
