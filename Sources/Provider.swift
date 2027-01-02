import Foundation

// Only status codes cross from the request to the pet. No stream content is displayed.
enum WorkStage: String {
    case preparing = "Preparing"
    case capture = "Capturing"
    case skills = "Loading skills"
    case connecting = "Connecting"
    case apps = "Checking apps"
    case reading = "Reading app"
    case folder = "Reading files"
    case skill = "Reading skill"
    case waiting = "Working"
    case thinking = "Thinking"
    case writing = "Writing"
    case finishing = "Finishing"

    static func codex(_ method: String?, _ params: JSONObject) -> WorkStage? {
        switch method {
        case "item/started":
            switch (params["item"] as? JSONObject)?["type"] as? String {
            case "reasoning": return .thinking
            case "agentMessage": return .writing
            default: return nil
            }
        case "item/agentMessage/delta": return .writing
        case "item/reasoning/summaryTextDelta", "item/reasoning/textDelta": return .thinking
        default: return nil
        }
    }

    static func claude(_ message: JSONObject) -> WorkStage? {
        guard message["type"] as? String == "stream_event",
              let event = message["event"] as? JSONObject else { return nil }
        let block = event["content_block"] as? JSONObject ?? event["delta"] as? JSONObject
        switch block?["type"] as? String {
        case "thinking", "thinking_delta": return .thinking
        case "text", "text_delta": return .writing
        default: return nil
        }
    }
}

final class WorkActivity: @unchecked Sendable {
    let provider: Provider
    private let lock = NSLock()
    private var current = WorkStage.preparing
    private let start = ProcessInfo.processInfo.systemUptime

    init(provider: Provider = .current) { self.provider = provider }
    var elapsed: Int { max(0, Int(ProcessInfo.processInfo.systemUptime - start)) }
    var stage: WorkStage {
        get { lock.lock(); defer { lock.unlock() }; return current }
        set { lock.lock(); current = newValue; lock.unlock() }
    }
}

enum Provider: String, CaseIterable {
    case codex = "Codex", claude = "Claude"
    static let key = "PromptCastProvider"
    static var current: Provider {
        Provider(rawValue: UserDefaults.standard.string(forKey:key) ?? "") ?? .codex
    }
    var ask: String { "Ask " + rawValue }
    var login: [String] { self == .codex ? ["login"] : ["auth","login"] }

    func executable() throws -> URL {
        if self == .codex { return try CodexRun.executable() }
        let home = FileManager.default.homeDirectoryForCurrentUser
        let paths = [home.appendingPathComponent(".local/bin/claude").path,
                     "/opt/homebrew/bin/claude","/usr/local/bin/claude"]
        guard let path = paths.first(where:FileManager.default.isExecutableFile) else {
            throw DraftError("Install Claude Code and sign in to use Claude.")
        }
        return URL(fileURLWithPath:path)
    }

    func signedIn() throws -> Bool {
        let process = Process(), pipe = Pipe()
        process.executableURL = try executable()
        if self == .claude { process.environment = ClaudeAppClient.claudeEnvironment(ProcessInfo.processInfo.environment) }
        process.arguments = self == .codex ? ["login","status"] : ["auth","status","--json"]
        process.standardInput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        process.standardOutput = pipe
        process.currentDirectoryURL = FileManager.default.temporaryDirectory
        try process.run()
        let timer = DispatchWorkItem { if process.isRunning { process.terminate() } }
        DispatchQueue.global().asyncAfter(deadline:.now()+8, execute:timer)
        defer { timer.cancel() }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        if self == .codex { return process.terminationStatus == 0 }
        return (try? JSONSerialization.jsonObject(with:data) as? JSONObject)?["loggedIn"] as? Bool == true
    }
}

// This adapter has no access to the Codex account, app catalog or remembered folder.
enum ClaudeWriter {
    static let arguments = ["--print","--safe-mode","--no-session-persistence","--strict-mcp-config",
                            "--tools","","--disable-slash-commands","--no-chrome","--permission-mode","dontAsk",
                            "--effort","high","--input-format","stream-json","--output-format","stream-json","--include-partial-messages","--verbose"]
    static func envelope(_ request: Data, image: Data?) throws -> Data {
        var parts: [JSONObject] = [["type":"text","text":String(decoding:request,as:UTF8.self)]]
        if let image {
            parts.append(["type":"image","source":["type":"base64","media_type":"image/png","data":image.base64EncodedString()]])
        }
        let input: JSONObject = ["type":"user","message":["role":"user","content":parts] as JSONObject]
        var data = try JSONSerialization.data(withJSONObject:input)
        data.append(10)
        return data
    }
    static func answer(_ data: Data) throws -> String {
        // Only the terminal result is output. Never forward assistant events or diagnostics.
        guard let last = data.split(separator:10).last,
              let obj = try? JSONSerialization.jsonObject(with:Data(last)) as? JSONObject,
              obj["type"] as? String == "result", obj["is_error"] as? Bool == false,
              let text = obj["result"] as? String, !text.trimmed.isEmpty else {
            throw DraftError("Claude returned no usable answer. Check Claude Code sign-in and availability.")
        }
        return text
    }
    // Consume newline-delimited events as they arrive and retain only the terminal result.
    static func readStream(_ handle: FileHandle, activity: WorkActivity) throws -> Data {
        var buffer = Data(), result = Data()
        while true {
            let bytes = handle.availableData
            buffer.append(bytes)
            guard buffer.count <= 16_000_000 else { throw DraftError("Claude response was too large.") }
            while let end = buffer.firstIndex(of:10) ?? (bytes.isEmpty && !buffer.isEmpty ? buffer.endIndex : nil) {
                let line = Data(buffer[..<end])
                buffer.removeSubrange(buffer.startIndex..<(end == buffer.endIndex ? end : end+1))
                guard let event = try? JSONSerialization.jsonObject(with:line) as? JSONObject else { continue }
                if let stage = WorkStage.claude(event) { activity.stage = stage }
                if event["type"] as? String == "result" { result = line }
            }
            if bytes.isEmpty { return result }
        }
    }
    static func perform(_ request: Data, image: Data?, in directory: URL, run: CodexRun) throws -> String {
        run.activity.stage = .connecting
        guard try Provider.claude.signedIn() else { throw DraftError("Sign in to Claude Code under AI Service & Apps, then retry.") }
        let task = Process(), input = Pipe(), output = Pipe()
        task.executableURL = try Provider.claude.executable()
        task.arguments = arguments
        task.environment = ClaudeAppClient.claudeEnvironment(ProcessInfo.processInfo.environment)
        task.currentDirectoryURL = directory
        task.standardInput = input
        task.standardOutput = output
        task.standardError = FileHandle.nullDevice
        let bytes = try envelope(request,image:image)
        try run.launch(task)
        let timer = DispatchWorkItem { [weak run] in run?.cancel("Claude timed out. Try again.") }
        DispatchQueue.global().asyncAfter(deadline:.now()+120,execute:timer)
        defer { timer.cancel() }
        DispatchQueue.global().async {
            try? input.fileHandleForWriting.write(contentsOf:bytes)
            try? input.fileHandleForWriting.close()
        }
        run.activity.stage = .waiting
        let data: Data
        do { data = try readStream(output.fileHandleForReading, activity:run.activity) }
        catch { if task.isRunning { task.terminate() }; throw error }
        run.activity.stage = .finishing
        task.waitUntilExit()
        try run.checkCancellation()
        guard task.terminationStatus == 0 else {
            throw DraftError("Claude Code failed. Check your sign-in and update the CLI if needed.")
        }
        return try answer(data)
    }
}

struct WritingProfile {
    var skills = [Skill]()
    var guidance = ""
    var folderGuidance = ""

    static func guidance(at root: URL, names: [String] = ["AGENTS.override.md","AGENTS.md"]) -> String {
        for name in names {
            let file = root.appendingPathComponent(name)
            guard let info = try? file.resourceValues(forKeys:[.isSymbolicLinkKey,.isRegularFileKey,.fileSizeKey]),
                  info.isSymbolicLink == false, info.isRegularFile == true, (info.fileSize ?? Int.max) <= 262144,
                  let text = try? String(contentsOf:file,encoding:.utf8), !text.trimmed.isEmpty else { continue }
            return String(text.prefix(32000))
        }
        return ""
    }

    func skill(_ name: String) throws -> Skill {
        guard let value = skills.first(where: { $0.id == name }) else { throw ContextServer.unsupported }
        return value
    }

    func validate(_ transform: Transform) throws {
        if let selected = transform.selectedSkill, selected.managed {
            guard let current = try? skill(selected.id), current.file == selected.file,
                  current.claudeSource == selected.claudeSource else {
                throw DraftError("This skill changed or was disabled. Refresh skills in the action list and choose again.")
            }
        }
    }
}
