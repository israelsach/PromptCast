import Foundation

// Extract IDs from the selected prompt only. Never request a user-supplied URL.
struct SlackLink: Hashable {
    let channel: String
    let timestamp: String
    let parent: String

    private static let pattern = try! NSRegularExpression(
        pattern: #"^https://[A-Za-z0-9-]+\.slack\.com/archives/([CDG][A-Z0-9]{2,24})/p([0-9]{16})(?:\?([^\s<>"()\]]*))?$"#)

    static func permalink(_ token: String) -> Self? {
        let input = token as NSString
        guard let match = pattern.firstMatch(in:token,range:NSRange(location:0,length:input.length)),
              let parts = URLComponents(string:token) else { return nil }
        let channel = input.substring(with:match.range(at:1))
        let digits = input.substring(with:match.range(at:2))
        let stamp = String(digits.prefix(10)) + "." + digits.suffix(6)
        let parents = (parts.queryItems ?? []).filter { $0.name == "thread_ts" }
        guard parents.isEmpty || (parents.count == 1 && parents[0].value != nil) else { return nil }
        let thread = parents.first?.value ?? stamp
        guard thread.range(of:#"^[0-9]{10}\.[0-9]{6}$"#,options:.regularExpression) != nil, thread <= stamp else { return nil }
        return Self(channel:channel,timestamp:stamp,parent:thread)
    }

    static func inPrompt(_ text: String) -> [SlackLink] {
        guard text.contains(".slack.com/archives/") else { return [] }
        var links = [Self]()
        var seen = Set<Self>()
        LinkToken.appCandidates(in:text) { token in
            if let link = permalink(token), seen.insert(link).inserted { links.append(link) }
            return true
        }
        return links
    }

    var arguments: [String: Any] {
        var args: [String: Any] = ["channel_id": channel, "message_ts": parent,
                                   "include_structured_content": true, "limit": 1]
        // Slack bounds are exclusive. Read a one-microsecond window on each
        // side of a linked reply and discard any parent returned with it.
        if parent != timestamp, let micros = Int64(timestamp.replacingOccurrences(of: ".", with: "")) {
            func stamp(_ n: Int64) -> String { String(format: "%lld.%06lld", n / 1_000_000, n % 1_000_000) }
            args["oldest"] = stamp(micros - 1)
            args["latest"] = stamp(micros + 1)
            args["limit"] = 2
        }
        return args
    }

    func message(from reply: [String: Any]) throws -> [String: String] {
        var payload = reply["structuredContent"] as? [String: Any]
        if payload == nil, let items = reply["content"] as? [[String: Any]], let body = items.first?["text"] as? String {
            payload = (try? JSONSerialization.jsonObject(with: Data(body.utf8))) as? [String: Any]
        }
        guard reply["isError"] as? Bool != true, let data = payload?["slack_data"] as? [String: Any],
              data["ok"] as? Bool == true, data["channel_id"] as? String == channel,
              let messages = data["messages"] as? [[String: Any]],
              let item = messages.first(where: { $0["ts"] as? String == timestamp }),
              let text = item["text"] as? String, !text.trimmed.isEmpty else {
            throw SlackLink.unavailable
        }
        return ["message": text, "reference": "/archives/\(channel)/p" + timestamp.replacingOccurrences(of: ".", with: "")]
    }
    static let unavailable = DraftError("Couldn’t read the linked Slack message. Check your Slack connection and access, or uncheck the Slack option to run without it.")
}
