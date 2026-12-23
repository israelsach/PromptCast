import AppKit
import ImageIO
import UniformTypeIdentifiers

// Re-encode only the image pixels, excluding file metadata and source paths.
enum Screenshot {
    static func png(from bytes: Data) throws -> Data {
        guard bytes.count <= 50_000_000, let source = CGImageSourceCreateWithData(bytes as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 4096
              ] as CFDictionary) else {
            throw DraftError("Couldn’t read the screenshot. Turn off Full screen to run with text only.")
        }
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
            throw DraftError("Unable to prepare this screenshot.")
        }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest), data.length <= 20_000_000 else {
            throw DraftError("This screenshot is too large. Turn off Full screen to run with text only.")
        }
        return data as Data
    }

    static func read(_ url: URL) throws -> Data {
        try png(from: Data(contentsOf: url, options: .mappedIfSafe))
    }

    typealias Completion = (Result<Data?, Error>) -> Void

    // Each request decides independently. Never reuse a previous screen.
    @MainActor static func prepare(include: Bool,
                                   capture: (@escaping Completion) -> Void,
                                   completion: @escaping Completion) {
        guard include else { completion(.success(nil)); return }
        capture { result in
            completion(result.flatMap { data in
                guard let data, !data.isEmpty else { return .failure(DraftError("Screen capture failed. Nothing was sent.")) }
                return .success(data)
            })
        }
    }

    @MainActor static func captureMain(_ completion: @escaping Completion) {
        let manager = FileManager.default
        let directory = manager.temporaryDirectory.appendingPathComponent("PromptCastCapture-\(UUID().uuidString)")
        do {
            try manager.createDirectory(at: directory, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        } catch { completion(.failure(error)); return }
        let target = directory.appendingPathComponent("selection.png")
        let windows = NSApp.windows.filter {
            $0.isVisible && ["PromptCast", "PromptCast Selection"].contains($0.title)
        }.map { ($0, $0.alphaValue, $0.ignoresMouseEvents) }
        for (window, _, _) in windows {
            window.ignoresMouseEvents = true
            window.alphaValue = 0
        }
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/sbin/screencapture")
        task.arguments = ["-m", "-x", "-tpng", target.path]
        task.standardOutput = FileHandle.nullDevice
        task.standardError = FileHandle.nullDevice
        // Let the window server hide PromptCast before capturing the main display.
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.25) {
            let manager = FileManager.default
            let outcome = Result<Data?, Error> {
                defer { try? manager.removeItem(at: directory) }
                try task.run()
                task.waitUntilExit()
                if task.terminationStatus != 0 || !manager.fileExists(atPath: target.path) {
                    throw DraftError("Screen capture failed. Check screen recording access or turn off Full screen. Nothing was sent.")
                }
                return try read(target)
            }
            RunLoop.main.perform(inModes: [.default, .modalPanel]) {
                for (window, alpha, ignoresMouse) in windows {
                    window.alphaValue = alpha
                    window.ignoresMouseEvents = ignoresMouse
                }
                completion(outcome)
            }
        }
    }
}

extension CodexRun {
    @MainActor func start(_ request: Transform, includeScreen: Bool, includeSlack: Bool, options: ContextOptions,
                          completion: @escaping (Result<String, Error>) -> Void) {
        if includeScreen { activity.stage = .capture }
        Screenshot.prepare(include: includeScreen, capture: Screenshot.captureMain) { [self] prepared in
            switch prepared {
            case .failure(let error): completion(.failure(error))
            case .success(let image):
                DispatchQueue.global(qos: .userInitiated).async {
                    let answer = Result { try self.perform(request, screenshot: image, includeSlack: includeSlack, options: options) }
                    RunLoop.main.perform(inModes: [.default, .modalPanel]) { completion(answer) }
                }
            }
        }
    }
}
