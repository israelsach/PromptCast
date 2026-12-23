import Foundation

@main struct ContextTest {
    static func main() throws {
        signal(SIGPIPE, SIG_IGN)
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let folder = tmp.appendingPathComponent("Research")
        let nested = folder.appendingPathComponent("Product Team")
        try fm.createDirectory(at:nested,withIntermediateDirectories:true)
        defer { try? fm.removeItem(at:tmp) }
        let file = nested.appendingPathComponent("Decision.md")
        let outside = tmp.appendingPathComponent("Outside.txt")
        let code = UUID().uuidString.prefix(8).lowercased()
        try "The spring launch code is \(code).".write(to:file,atomically:true,encoding:.utf8)
        try "off limits".write(to:outside,atomically:true,encoding:.utf8)
        for name in [".hidden.md", "credentials.json", "secret.env", "private_key.txt"] {
            try "off limits".write(to:folder.appendingPathComponent(name),atomically:true,encoding:.utf8)
        }
        try fm.createSymbolicLink(at:folder.appendingPathComponent("Alias.txt"),withDestinationURL:outside)
        try fm.createSymbolicLink(at:folder.appendingPathComponent("Escape"),withDestinationURL:tmp)
        let reader = try FolderReader(folder)
        let listed = try reader.search("")
        guard listed == "Product Team/Decision.md" else { print("Unexpected listing",listed.debugDescription); exit(1) }
        let hit = try reader.search("SPRING")
        precondition(hit.contains(code))
        let found = try reader.read(listed,offset:0)
        precondition(found.contains(code))
        for path in ["../Outside.txt","Escape/Outside.txt","Alias.txt",outside.path,".hidden.md","credentials.json","private_key.txt"] {
            precondition((try? reader.read(path,offset:0)) == nil)
        }
        precondition((try? FolderReader(outside)) == nil)
        precondition((try? reader.read(listed,offset:-1)) == nil)
        print("PASS • folder selection, nested search, hidden files, path traversal and symlink isolation.")
        let safe: JSONObject = ["annotations":["readOnlyHint":true,"destructiveHint":false], "inputSchema":["type":"object"]]
        let unsafe: JSONObject = ["annotations":["readOnlyHint":false], "inputSchema":["type":"object"]]
        let destructive: JSONObject = ["annotations":["readOnlyHint":true,"destructiveHint":true], "inputSchema":["type":"object"]]
        let inventory: JSONObject = ["github.fetch_pr":safe, "slack.slack_read_thread":safe, "gmail.send":unsafe,
            "unknown.tool":JSONObject(), "sites.get_environment_variables":safe, "s.delete":destructive]
        let catalog = AppCatalog(inventory:inventory,includeSlack:true)
        precondition(catalog.tools.count == 2 && catalog.tools["github.fetch_pr"] != nil)
        precondition((try? catalog.schema("gmail.send")) == nil)
        precondition(AppCatalog(inventory:inventory,includeSlack:false).names == "github.fetch_pr")
        let disabled: JSONObject = ["runtimeStatus":"disabled","tools":JSONObject()]
        try ContextServer.verifyWriter(["data":[disabled]])
        try ContextServer.verifyWriter(["data":[JSONObject](), "nextCursor":NSNull()])
        let unsafeStatuses: [JSONObject] = [
            [:], ["data":[disabled], "nextCursor":"another page"],
            ["data":[["runtimeStatus":"starting","tools":JSONObject()]]],
            ["data":[["runtimeStatus":"connected","tools":JSONObject()]]],
            ["data":[["runtimeStatus":"disabled","tools":["unexpected":safe]]]]
        ]
        for status in unsafeStatuses {
            do { try ContextServer.verifyWriter(status); fatalError("Unverified writer accepted") }
            catch is DraftError {}
        }
        print("PASS • writer rejects connected, incomplete and unverified MCP inventories.")
        let options = ContextOptions(apps:false,folder:folder)
        precondition(!ContextOptions().enabled && options.enabled && ContextOptions(apps:true).enabled)
        print("PASS • connector read filter, write exclusion, sensitive operations and Slack opt-out.")
        if CommandLine.arguments.contains("--live") {
            let query = Transform.prompt("Return only the spring launch code from Decision.md in the selected folder.")
            let result = try CodexRun().perform(query,options:options)
            guard result.lowercased().contains(code) else { throw DraftError("Folder lookup failed.") }
            let path = tmp.appendingPathComponent("SKILL.md")
            try "Replace [code] in the input with the exact spring launch code from Decision.md in the selected folder. Return only the completed line.".write(to:path,atomically:true,encoding:.utf8)
            let skill = Skill(id:"example",file:path)
            let answer = try CodexRun().perform(.apply(skill,to:"Spring: [code]"),options:ContextOptions(apps:true,folder:folder))
            guard answer.lowercased().contains(code) else { throw DraftError("Skill with folder context failed.") }
            print("PASS • live prompt and skill both used the selected folder.")
        }
        try fm.removeItem(at:file)
        try fm.createSymbolicLink(at:file,withDestinationURL:outside)
        precondition((try? reader.read(listed,offset:0)) == nil)
    }
}
