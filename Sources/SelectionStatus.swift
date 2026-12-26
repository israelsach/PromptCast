import AppKit
import SwiftUI

// Session-only event metadata. Never store a selection, target app or provider output here.
struct SelectionAttempt {
    enum Stage: String {
        case busy = "Already handling a request"
        case existing = "Picker already open"
        case editor = "No other app in front"
        case denied = "Selection access unavailable"
        case reading = "Reading selection"
        case focus = "Focus changed"
        case empty = "Couldn’t read selection"
        case picker = "Opened picker"
    }

    let id = UUID()
    let time = Date()
    private let start = ProcessInfo.processInfo.systemUptime
    private(set) var stage: Stage = .reading
    private(set) var pickerMilliseconds: Int?

    mutating func update(_ stage: Stage, for attempt: UUID) {
        guard attempt == id else { return }
        self.stage = stage
        if stage == .picker { pickerMilliseconds = Int((ProcessInfo.processInfo.systemUptime - start) * 1000) }
    }

    var summary: String {
        time.formatted(date:.omitted,time:.standard) + " · " + stage.rawValue +
            (pickerMilliseconds.map { " · \($0) ms" } ?? "")
    }
}

// Services returns a private pasteboard without an acknowledgement from the host.
// Retain one answer briefly. Only an explicit Copy action touches the general board.
final class ServiceRecovery: ObservableObject {
    @Published private(set) var available = false
    private var answer: (text: String, links: [Links.Link])?
    private var timer: Timer?
    private var deadline = Date.distantPast

    deinit { timer?.invalidate() }

    func keep(_ text: String, references: [Links.Link], seconds: TimeInterval = 60) {
        dismiss()
        guard !text.trimmed.isEmpty, seconds > 0 else { return }
        answer = (text,references)
        deadline = Date(timeIntervalSinceNow:seconds)
        let expiry = Timer(fire:deadline,interval:0,repeats:false) { [weak self] _ in self?.dismiss() }
        timer = expiry
        RunLoop.main.add(expiry,forMode:.common)
        RunLoop.main.add(expiry,forMode:.modalPanel)
        available = true
    }

    func dismiss() {
        timer?.invalidate()
        timer = nil
        answer = nil
        available = false
    }

    func copy(to board: NSPasteboard = .general) -> Bool {
        guard Date() < deadline, let answer else { dismiss(); return false }
        guard Links.write(answer.text,to:board,references:answer.links) else { return false }
        dismiss()
        return true
    }
}

struct RecoveryBar: View {
    @ObservedObject var recovery: ServiceRecovery
    var body: some View {
        if recovery.available {
            HStack {
                Text("Last Services answer · kept for 1 min").foregroundStyle(Ink.secondary)
                Spacer()
                Button("Copy last answer") { if !recovery.copy() { NSSound.beep() } }
                    .buttonStyle(.link)
                Button("Dismiss",action:recovery.dismiss).buttonStyle(.plain)
            }.font(.system(size:12)).padding(.horizontal,18).padding(.vertical,6)
        }
    }
}

struct SelectionStatusView: View {
    @ObservedObject var editor: Editor
    @ObservedObject var settings = ServiceSettings.shared
    let enable: () -> Void
    private let bundle = Bundle.main

    var body: some View {
        VStack(alignment:.leading,spacing:10) {
            HStack {
                Label(editor.trusted ? "Selection access available" : "Selection access unavailable",
                      systemImage:editor.trusted ? "checkmark.circle" : "exclamationmark.circle")
                    .font(.headline).foregroundStyle(editor.trusted ? Ink.active : Ink.coral)
                Spacer()
                Button("Recheck",action:editor.recheck)
            }
            let version = bundle.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "—"
            let build = bundle.object(forInfoDictionaryKey:"CFBundleVersion") as? String ?? "—"
            let identifier = bundle.bundleIdentifier ?? "—"
            let copies = NSRunningApplication.runningApplications(withBundleIdentifier:identifier).count
            Text("PromptCast \(version) (\(build)) · \(identifier)").fontWeight(.medium)
            Text(verbatim:bundle.bundlePath).textSelection(.enabled).foregroundStyle(.secondary)
            if copies > 1 { Text("\(copies) copies running. Check which copy owns the shortcut.").foregroundStyle(Ink.coral) }
            Button("Show this copy in Finder") { NSWorkspace.shared.activateFileViewerSelecting([bundle.bundleURL]) }
            Divider()
            Text(verbatim:editor.registration)
            Text("Last shortcut · " + (editor.lastShortcut?.summary ?? "None this session"))
            Text("Use Selected Text menu · " + (editor.lastMenu?.summary ?? "None this session"))
            Text("In supported apps, right-click a selection and choose Services → Rewrite with PromptCast. Services bypasses the shortcut.")
                .foregroundStyle(.secondary)
            if !editor.trusted { Button("Enable selection access…",action:enable) }
            if let receipt = settings.lastReceipt {
                Divider()
                Text("Last request").font(.headline)
                ScrollView {
                    Text(verbatim:receipt.description).frame(maxWidth:.infinity,alignment:.leading)
                }.frame(maxHeight:86)
            }
        }.font(.system(size:13)).fixedSize(horizontal:false,vertical:true).frame(width:368,alignment:.leading).padding(16)
    }
}
