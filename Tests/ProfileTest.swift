import Foundation

@main struct ProfileTest {
    static func main() throws {
        signal(SIGPIPE,SIG_IGN)
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("Profile-" + UUID().uuidString)
        defer { try? fm.removeItem(at:root) }
        func fixture(_ name: String, _ body: String) throws -> URL {
            let path = root.appendingPathComponent(name)
            try fm.createDirectory(at:path.deletingLastPathComponent(),withIntermediateDirectories:true)
            try body.write(to:path,atomically:true,encoding:.utf8)
            return path
        }
        let personal = try fixture(".agents/skills/text-refinement/SKILL.md","Outline\nExample: a → B\nKeep all punctuation!")
        let other = try fixture("plugins/one/SKILL.md","Plugin one")
        let second = try fixture("plugins/two/SKILL.md","Plugin two")
        let disabled = try fixture("plugins/hidden/SKILL.md","Hidden")
        func row(_ url: URL, _ plugin: String? = nil, enabled: Bool = true) -> JSONObject {
            var r: JSONObject = ["name":"text-refinement","scope":"user","path":url.path,"enabled":enabled]
            if let plugin { r["pluginId"] = plugin }
            return r
        }
        let skills = Skill.fromCLI([row(second,"second"),row(disabled,"off",enabled:false),
                                    row(other,"first"),row(personal),row(other,"first")],home:root)
        let profile = WritingProfile(skills:skills)
        let chosen = try profile.skill("text-refinement")
        precondition(chosen.file == personal && skills.count == 3)
        precondition((try? profile.skill("text-refinement · first").instructions()) == "Plugin one")
        precondition((try? profile.skill("text-refinement · second").instructions()) == "Plugin two")
        precondition((try? profile.skill("text-refinement · off")) == nil)
        let selected = try Transform.selection("when can we ship?",mode:chosen.id,skills:skills)
        let data = try selected.request()
        let json = try JSONSerialization.jsonObject(with:data[data.firstIndex(of:123)!...]) as! [String:String]
        precondition(json["instructions"] == (try? String(contentsOf:personal,encoding:.utf8)))
        precondition(json["sourceText"] == "when can we ship?")
        try "New instructions".write(to:personal,atomically:true,encoding:.utf8)
        try profile.validate(selected)
        let edited = try selected.request()
        let changed = try JSONSerialization.jsonObject(with:edited[edited.firstIndex(of:123)!...]) as! [String:String]
        precondition(changed["instructions"] == "New instructions")
        do { try WritingProfile().validate(selected); fatalError("Disabled file allowed") } catch is DraftError {}
        let guide = try fixture("AGENTS.md","Use short sentences.")
        precondition(WritingProfile.guidance(at:root) == "Use short sentences.")
        let override = try fixture("AGENTS.override.md","Use numbered lines.")
        precondition(WritingProfile.guidance(at:root) == "Use numbered lines.")
        try fm.removeItem(at:override)
        try fm.createSymbolicLink(at:override,withDestinationURL:guide)
        precondition(WritingProfile.guidance(at:root) == "Use short sentences.")
        print("PASS • exact skill bytes, same-name plugins, priority, disabled skills and guidance.")
        let safe: JSONObject = ["annotations":["readOnlyHint":true,"destructiveHint":false],"inputSchema":JSONObject()]
        let inventory: JSONObject = ["github.fetch":safe,"gmail.send":safe,"gmail.search_emails":safe,
                                     "slack.slack_read_thread":safe,"slack.slack_search_public":safe]
        precondition(AppCatalog(inventory:inventory,includeSlack:true,approved:[]).tools.isEmpty)
        precondition(AppCatalog(inventory:inventory,includeSlack:true,approved:["github"]).names == "github.fetch")
        precondition(AppCatalog(inventory:inventory,includeSlack:false,approved:["gmail","slack"]).names == "gmail.search_emails")
        precondition(AppCatalog(inventory:inventory,includeSlack:true,approved:["slack"]).names == "slack.slack_read_thread")
        for transform in [Transform.prompt("https://sample.slack.com/archives/C123/p1234567890123456"),
                          .apply(chosen,to:"https://sample.slack.com/archives/C123/p1234567890123456")] {
            precondition(transform.slackLinks(include:false).isEmpty && transform.slackLinks(include:true).count == 1)
        }
        // The master switch is usable before the first approval and never grants access on its own.
        precondition(ContextOptions(apps:true).allowed.isEmpty)
        precondition(ContextOptions(apps:true,approved:["github"]).allowed == ["github"])
        precondition(ContextOptions(apps:false,approved:["gmail"]).allowed.isEmpty)
        precondition(ContextOptions(apps:true,provider:.claude,approved:["gmail"]).allowed.isEmpty)
        precondition(WorkStage.codex("item/started",["item":["type":"reasoning"]]) == .thinking)
        precondition(WorkStage.codex("item/agentMessage/delta",["delta":"dummy"]) == .writing)
        precondition(WorkStage.codex("unknown",[:]) == nil)
        precondition(WorkStage.claude(["type":"stream_event","event":["content_block":["type":"thinking"]]]) == .thinking)
        let stream = Pipe()
        let activity = WorkActivity(provider:.claude)
        let chunks = """
        {"type":"system"}
        {"type":"stream_event","event":{"delta":{"type":"text_delta","text":"draft"}}}
        {"type":"result","is_error":false,"result":"Final"}
        """
        try stream.fileHandleForWriting.write(contentsOf:Data(chunks.utf8))
        try stream.fileHandleForWriting.close()
        let final = try ClaudeWriter.answer(ClaudeWriter.readStream(stream.fileHandleForReading,activity:activity))
        precondition(final == "Final" && activity.stage == .writing && activity.elapsed >= 0)
        print("PASS • progress stages, elapsed time and final-only Claude output.")
        let bytes = try ClaudeWriter.envelope(data,image:Data([1,2,3]))
        let message = try JSONSerialization.jsonObject(with:bytes) as! JSONObject
        let parts = (message["message"] as! JSONObject)["content"] as! [JSONObject]
        precondition(parts.count == 2 && parts[1]["type"] as? String == "image")
        precondition(ClaudeWriter.arguments.contains("--safe-mode") && ClaudeWriter.arguments.contains("--no-session-persistence"))
        precondition(ClaudeWriter.arguments[ClaudeWriter.arguments.firstIndex(of:"--tools")! + 1].isEmpty)
        let good = try ClaudeWriter.answer(Data(("{\"type\":\"system\"}\n" + #"{"type":"result","result":"OK","is_error":false}"# + "\n").utf8))
        precondition(good == "OK")
        precondition((try? ClaudeWriter.answer(Data(#"{"type":"result","result":"Error","is_error":true}"#.utf8))) == nil)
        print("PASS • app consent, Slack link restrictions, Claude isolation and input/output envelopes.")
        guard CommandLine.arguments.contains("--live") else { return }
        let enabled = try ContextServer.discover().skills
        guard let refiner = enabled.first(where: { $0.id == "text-refinement" }) else { throw DraftError("Missing personal skill.") }
        let query = "when can we ship?"
        let ask = CodexRun()
        let answer = try ask.perform(.prompt(query))
        guard !answer.trimmed.isEmpty, answer.lowercased() != query else { throw DraftError("No answer") }
        let edit = CodexRun()
        let polished = try edit.perform(.apply(refiner,to:query))
        guard edit.usedSkills.first == refiner.file, polished.trimmed == "When can we ship?" else { throw DraftError("Unexpected edit") }
        let prompt = CodexRun()
        let fromPrompt = try prompt.perform(.prompt("Use my personal text-refinement skill to polish this draft. Return only the polished text: when can we ship?"))
        guard prompt.usedSkills.contains(refiner.file), fromPrompt.trimmed == "When can we ship?" else { throw DraftError("Personal skill was not loaded.") }
        print("PASS • direct question, explicit skill and on-demand skill with matching file.")
        let noApps = CodexRun()
        let plain = try noApps.perform(.prompt("Return only the word cypress."), options:ContextOptions(apps:true,approved:["missing-test-app"]))
        guard plain.lowercased().contains("cypress"), !noApps.contextNotice.isEmpty, noApps.usedServices.isEmpty else { throw DraftError("Missing app blocked text") }
        print("PASS • unavailable app falls back to writing with visible notice.")
    }
}
