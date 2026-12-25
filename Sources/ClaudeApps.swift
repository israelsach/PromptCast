import Foundation

// App access is independent of both the Codex account and the Claude writer.
// Only local, fixed CLI operations are permitted. No draft, skill, search term,
// model output, arbitrary URL or command line is ever sent to these clients.
enum ClaudeApp: String, CaseIterable {
    case github, slack, docs
    var name: String {
        switch self {
        case .github: return "GitHub"
        case .slack: return "Slack"
        case .docs: return "Google Docs"
        }
    }
    var command: String {
        switch self {
        case .github: return "gh"
        case .slack: return "slack"
        case .docs: return "gws"
        }
    }
    var setup: URL {
        switch self {
        case .github: return URL(string:"https://cli.github.com/manual/gh_auth_login")!
        case .slack: return URL(string:"https://docs.slack.dev/tools/slack-cli/reference/commands/slack_api/")!
        case .docs: return URL(string:"https://github.com/googleworkspace/cli#authentication")!
        }
    }
    var executable: URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let paths = ["/opt/homebrew/bin","/usr/local/bin",home + "/.local/bin",home + "/.slack/bin"]
        return paths.map { URL(fileURLWithPath:$0).appendingPathComponent(command) }
            .first { FileManager.default.isExecutableFile(atPath:$0.path) }
    }
    static var installed: Set<Self> { Set(allCases.filter { $0.executable != nil }) }
    var unavailable: DraftError {
        switch self {
        case .github: return DraftError("GitHub unavailable. Check gh sign-in and repository access.")
        case .slack: return DraftError("Slack unavailable. Check the CLI account, workspace and message access.")
        case .docs: return DraftError("Google Docs unavailable. Check gws sign-in and document access.")
        }
    }
}

struct ClaudeAppAccess: Equatable {
    static let enabledKey = "PromptCastClaudeUseApps"
    static let approvedKey = "PromptCastClaudeApprovedApps"
    var enabled = false
    private(set) var approved = Set<ClaudeApp>()
    var effective: Set<ClaudeApp> { enabled ? approved : [] }

    init(defaults: UserDefaults) {
        enabled = defaults.bool(forKey:Self.enabledKey)
        approved = Set((defaults.stringArray(forKey:Self.approvedKey) ?? []).compactMap(ClaudeApp.init(rawValue:)))
    }
    func save(to defaults: UserDefaults) {
        defaults.set(enabled,forKey:Self.enabledKey)
        defaults.set(approved.map(\.rawValue).sorted(),forKey:Self.approvedKey)
    }
    mutating func allow(_ apps: Set<ClaudeApp>, _ on: Bool, installed: Set<ClaudeApp>) {
        if on {
            let additions = apps.intersection(installed)
            guard !additions.isEmpty else { return }
            approved.formUnion(additions)
            enabled = true
        } else {
            approved.subtract(apps)
            if approved.isEmpty { enabled = false }
        }
    }
}

struct ClaudeAppLink: Hashable, Identifiable {
    private enum Target: Hashable {
        case github(repo:String, number:Int, pull:Bool)
        case slack(workspace:String, message:SlackLink)
        case docs(String)
    }
    private let target: Target
    var id: Self { self }
    var app: ClaudeApp {
        switch target {
        case .github: return .github
        case .slack: return .slack
        case .docs: return .docs
        }
    }
    var label: String {
        switch target {
        case let .github(repo,number,pull): return "GitHub · " + repo + (pull ? " PR #" : " #") + String(number)
        case let .slack(workspace,message): return "Slack · " + workspace + " · " + message.channel + " / " + message.timestamp
        case let .docs(id): return "Google Docs · " + id
        }
    }

    private static let urlPattern = try! NSRegularExpression(
        pattern:#"(?<![\w:/?=&.%-])https://(?:github\.com|docs\.google\.com|[a-zA-Z0-9-]+\.slack\.com)/[^\s<>"()\]]+"#)
    static func inPrompt(_ text: String, allowed: Set<ClaudeApp>) -> [Self] {
        guard !allowed.isEmpty, text.utf8.count < 256_000, text.contains("https://") else { return [] }
        let span = NSRange(text.startIndex...,in:text)
        var links = [Self]()
        urlPattern.enumerateMatches(in:text,range:span) { match,_,stop in
            guard let match, match.range.length <= 2048, let range = Range(match.range,in:text) else { return }
            var token = String(text[range])
            while let end = token.last, ".,!;:'".contains(end) { token.removeLast() }
            guard let link = Self(token), allowed.contains(link.app), !links.contains(where:{ $0.label == link.label }) else { return }
            links.append(link)
            if links.count == 5 { stop.pointee = true }
        }
        return links
    }

    private init?(_ token: String) {
        guard let parts = URLComponents(string:token), let host = parts.host, parts.scheme == "https",
              parts.user == nil, parts.password == nil, parts.port == nil else { return nil }
        let path = parts.percentEncodedPath
        let components = path.split(separator:"/").map(String.init)
        if host == "github.com" {
            guard path.range(of:#"^/[A-Za-z0-9][A-Za-z0-9-]{0,38}/[A-Za-z0-9._-]{1,100}/(issues|pull)/[1-9][0-9]{0,9}/?$"#,options:.regularExpression) != nil,
                  ![".",".."].contains(components[1]), let number = Int(components[3]) else { return nil }
            target = .github(repo:components[0] + "/" + components[1],number:number,pull:components[2] == "pull")
        } else if host == "docs.google.com" {
            guard path.range(of:#"^/document/(?:u/[0-9]+/)?d/[A-Za-z0-9_-]{10,160}(?:/(?:edit|view|preview|copy)?)?$"#,options:.regularExpression) != nil else { return nil }
            target = .docs(components[1] == "u" ? components[4] : components[2])
        } else {
            guard host.range(of:#"^[a-z0-9-]{1,63}\.slack\.com$"#,options:.regularExpression) != nil,
                  path.range(of:#"^/archives/[CDG][A-Z0-9]{2,24}/p[0-9]{16}$"#,options:.regularExpression) != nil,
                  let link = SlackLink.inPrompt(token).first else { return nil }
            target = .slack(workspace:host,message:link)
        }
    }

    typealias Read = (ClaudeApp,[String],CodexRun) throws -> JSONObject

    func fetch(allowed: Set<ClaudeApp>, run: CodexRun, read: Read = ClaudeAppClient.read) throws -> ClaudeSource {
        guard allowed.contains(app) else { throw DraftError("App access is off.") }
        try run.checkCancellation()
        let text: String
        switch target {
        case let .github(repo,number,pull):
            let endpoint = "repos/" + repo + (pull ? "/pulls/" : "/issues/") + String(number)
            let result = try read(app,["api","--hostname","github.com","--method","GET",endpoint],run)
            let expected = "https://github.com/" + repo + (pull ? "/pull/" : "/issues/") + String(number)
            guard result["number"] as? Int == number,
                  (result["html_url"] as? String)?.lowercased() == expected.lowercased(),
                  let title = result["title"] as? String, let state = result["state"] as? String else { throw app.unavailable }
            text = title + " (" + state + ")\n" + (result["body"] as? String ?? "")
        case let .slack(workspace,message):
            let flags = ["--no-color","--skip-update"]
            // Slack defines auth.test as POST. It only checks the current identity.
            let identity = try read(app,["api","auth.test","--method","POST"] + flags,run)
            guard identity["ok"] as? Bool == true, let address = identity["url"] as? String,
                  URLComponents(string:address)?.host?.lowercased() == workspace else {
                throw DraftError("Slack workspace mismatch or sign-in required. No message was requested.")
            }
            try run.checkCancellation()
            let reply = message.timestamp != message.parent
            var args = ["api",reply ? "conversations.replies" : "conversations.history",
                        "channel=" + message.channel,"oldest=" + message.timestamp,"latest=" + message.timestamp,
                        "inclusive=true","limit=1"]
            if reply { args.append("ts=" + message.parent) }
            let result = try read(app,args + ["--method","GET"] + flags,run)
            guard result["ok"] as? Bool == true, let rows = result["messages"] as? [JSONObject],
                  let exact = rows.first(where:{ $0["ts"] as? String == message.timestamp }),
                  !reply || exact["thread_ts"] as? String == message.parent,
                  exact["subtype"] as? String != "message_deleted",
                  let body = exact["text"] as? String else { throw app.unavailable }
            text = body
        case let .docs(id):
            let params = ["documentId":id,"fields":"documentId,body(content(paragraph(elements(textRun(content)))))"]
            let data = try JSONSerialization.data(withJSONObject:params,options:.sortedKeys)
            let result = try read(app,["docs","documents","get","--params",String(decoding:data,as:UTF8.self),"--format","json"],run)
            guard result["documentId"] as? String == id, let body = result["body"] as? JSONObject,
                  let content = body["content"] as? [JSONObject] else { throw app.unavailable }
            var paragraphs = ""
            for block in content {
                guard let paragraph = block["paragraph"] as? JSONObject,
                      let elements = paragraph["elements"] as? [JSONObject] else { continue }
                for element in elements {
                    if let segment = element["textRun"] as? JSONObject, let words = segment["content"] as? String {
                        paragraphs += words
                    }
                }
                if paragraphs.utf8.count > 16_000 { break }
            }
            text = paragraphs
        }
        try run.checkCancellation()
        guard !text.trimmed.isEmpty else { throw app.unavailable }
        let cleaned = text.trimmed
        let sample = cleaned.prefix(4000)
        return ClaudeSource(kind:.app,path:label,text:String(sample) + (sample.endIndex < cleaned.endIndex ? "…" : ""),link:self)
    }
}

enum ClaudeAppClient {
    static func claudeEnvironment(_ inherited: [String:String]) -> [String:String] {
        let clientKeys: Set<String> = ["GH_TOKEN","GITHUB_TOKEN","SLACK_BOT_TOKEN","SLACK_USER_TOKEN",
                                       "GOOGLE_WORKSPACE_CLI_TOKEN","GOOGLE_WORKSPACE_CLI_CREDENTIALS_FILE"]
        return inherited.filter { !clientKeys.contains($0.key) }
    }

    // Use the app's own sign-in. Do not forward unrelated provider credentials,
    // CLI debug flags or arbitrary executable hooks inherited from the shell.
    static func environment(for app: ClaudeApp, inherited: [String:String]) -> [String:String] {
        var keys: Set<String> = ["HOME","PATH","USER","LOGNAME","LANG","TMPDIR","XDG_CONFIG_HOME","XDG_CACHE_HOME",
                                 "HTTPS_PROXY","HTTP_PROXY","NO_PROXY","SSL_CERT_FILE","SSL_CERT_DIR"]
        switch app {
        case .github: keys.formUnion(["GH_TOKEN","GITHUB_TOKEN","GH_CONFIG_DIR"])
        case .slack: keys.formUnion(["SLACK_BOT_TOKEN","SLACK_USER_TOKEN"])
        case .docs: keys.formUnion(["GOOGLE_WORKSPACE_CLI_CONFIG_DIR","GOOGLE_WORKSPACE_CLI_CREDENTIALS_FILE",
                                    "GOOGLE_WORKSPACE_CLI_TOKEN","GOOGLE_APPLICATION_CREDENTIALS"])
        }
        var values = inherited.filter { keys.contains($0.key) }
        values["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"
        values["GH_PROMPT_DISABLED"] = "1"
        values["GH_NO_UPDATE_NOTIFIER"] = "1"
        values["NO_COLOR"] = "1"
        return values
    }

    static func read(_ app: ClaudeApp, arguments: [String], run: CodexRun) throws -> JSONObject {
        guard let executable = app.executable else { throw app.unavailable }
        let fm = FileManager.default
        let directory = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at:directory,withIntermediateDirectories:false,attributes:[.posixPermissions:0o700])
        defer { try? fm.removeItem(at:directory) }
        let task = Process(), output = Pipe()
        task.executableURL = executable
        task.currentDirectoryURL = directory
        task.arguments = arguments
        task.standardInput = FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        task.standardOutput = output
        task.environment = environment(for:app,inherited:ProcessInfo.processInfo.environment)
        try run.checkCancellation()
        try run.launch(task)
        let timer = DispatchWorkItem { if task.isRunning { task.terminate() } }
        DispatchQueue.global().asyncAfter(deadline:.now()+12,execute:timer)
        defer { timer.cancel() }
        var bytes = Data()
        while true {
            let chunk = output.fileHandleForReading.availableData
            if chunk.isEmpty { break }
            guard bytes.count + chunk.count <= 2_000_000 else {
                if task.isRunning { task.terminate() }
                try? output.fileHandleForReading.close()
                throw DraftError("The app reply was too large. Try a shorter source.")
            }
            bytes.append(chunk)
        }
        task.waitUntilExit()
        try run.checkCancellation()
        guard task.terminationStatus == 0,
              let result = try? JSONSerialization.jsonObject(with:bytes) as? JSONObject else { throw app.unavailable }
        return result
    }
}
