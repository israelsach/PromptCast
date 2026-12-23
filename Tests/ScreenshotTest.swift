import AppKit

@main struct ScreenshotTest {
    @MainActor static func main() throws {
        // Synthetic screenshot for integration tests. No user screen or clipboard is read.
        let size = NSSize(width: 720, height: 160)
        let image = NSImage(size: size)
        image.lockFocus()
        NSColor.white.setFill()
        NSRect(origin: .zero, size: size).fill()
        ("Room: Maple 42" as NSString).draw(at: NSPoint(x: 45, y: 42),
            withAttributes: [.font: NSFont.boldSystemFont(ofSize: 60), .foregroundColor: NSColor.black])
        image.unlockFocus()
        let png = try Screenshot.png(from: image.tiffRepresentation!)
        precondition(png.starts(with: [137,80,78,71,13,10,26,10]))
        precondition((try? Screenshot.png(from: Data("not an image".utf8))) == nil)
        let fixture = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(".build/sample.png")
        try png.write(to: fixture, options: .atomic)
        let attachment = try Screenshot.read(fixture)
        var captures = 0
        var replies = 0
        for include in [false, true, false] {
            Screenshot.prepare(include: include, capture: { callback in
                captures += 1
                callback(.success(attachment))
            }) { outcome in
                guard case let .success(data) = outcome else { fatalError("unexpected screen error") }
                precondition(data == (include ? attachment : nil))
                replies += 1
            }
        }
        precondition(captures == 1 && replies == 3)
        var blocked = 0
        for failure in [Result<Data?, Error>.failure(DraftError("Access denied")), .success(nil), .success(Data())] {
            Screenshot.prepare(include: true, capture: { $0(failure) }) { outcome in
                guard case .failure = outcome else { fatalError("Failed capture should stop the request") }
                blocked += 1
            }
        }
        precondition(blocked == 3)
        print("PASS • screen off, on, off again, failed and empty captures.")
        let request = Transform.prompt("In the sentence ‘The review is in [room].’ replace [room] with the room name and number shown in the attached image. Return just the completed sentence.")
        let normal = String(decoding: try request.request(), as: UTF8.self)
        let visual = String(decoding: try request.request(withScreenshot: true), as: UTF8.self)
        precondition(!normal.contains("attached screenshot") && visual.contains("attached screenshot"))
        precondition(!visual.contains("Maple"))
        print("PASS • screenshot decoding, invalid input, optional visual context and clean request text.")
        if CommandLine.arguments.contains("--live") {
            let reply = try CodexRun().perform(request, screenshot: attachment)
            guard reply.contains("Maple 42") else { throw DraftError("Expected room name in reply") }
            let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
            defer { try? FileManager.default.removeItem(at: root) }
            let file = root.appendingPathComponent("SKILL.md")
            try "Replace [room] with the room name and number shown in the image. Return only the completed sentence."
                .write(to: file, atomically: true, encoding: .utf8)
            let run = CodexRun()
            let skill = Skill(id: "room-name", file: file)
            let result = try run.perform(.apply(skill, to: "The review is in [room]."), screenshot: attachment,
                                         includeSlack: false, options: ContextOptions(apps: true, approved: ["slack"]))
            guard result.contains("Maple 42"), run.usedSkills == [file], run.usedServices.isEmpty else {
                throw DraftError("Expected the selected skill to use the image without connected apps")
            }
            print("PASS • synthetic image in both prompt and selected skill modes.")
        }
    }
}
