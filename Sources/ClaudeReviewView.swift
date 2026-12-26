import AppKit
import SwiftUI

// One local search per review or explicit query. The model receives only the
// checked snapshots. App reads require a separate click for each link.
struct ClaudeReviewView: View {
    let review: ClaudeReview
    let screen: Bool
    let compact: Bool
    let back: () -> Void
    let approve: ([ClaudeSource]) -> Void
    @ObservedObject private var settings = ServiceSettings.shared
    @State private var fetching: ClaudeAppLink?
    @State private var client: CodexRun?
    @State private var failures = [ClaudeAppLink:String]()
    @State private var search = ""
    @State private var running: CodexRun?
    @State private var selection = ClaudeScope.ReviewSelection()
    @State private var expanded: String?
    @State private var searched = ""
    @State private var submitted = false

    private func stopFetch() {
        client?.cancel()
        client = nil
        fetching = nil
    }

    private func fetch(_ link: ClaudeAppLink) {
        let allowed = settings.claudeApps.effective
        guard client == nil, running == nil, settings.provider == .claude,
              review.scope.links.contains(link), allowed.contains(link.app) else { return }
        let task = CodexRun()
        client = task
        fetching = link
        failures[link] = nil
        DispatchQueue.global(qos:.userInitiated).async {
            let result = Result { try link.fetch(allowed:allowed,run:task) }
            RunLoop.main.perform(inModes:[.default,.modalPanel]) {
                guard client === task else { return }
                client = nil
                fetching = nil
                guard settings.provider == .claude, settings.claudeApps.effective.contains(link.app) else { return }
                switch result {
                case .success(let source):
                    selection.attach(source)
                    expanded = source.id
                case .failure(let error):
                    failures[link] = (error as? DraftError ?? link.app.unavailable).localizedDescription
                }
            }
        }
    }

    private func appRow(_ link: ClaudeAppLink) -> some View {
        VStack(alignment:.leading,spacing:4) {
            HStack {
                Image(systemName:"link").foregroundStyle(Ink.accent)
                Text(verbatim:link.label).lineLimit(1).truncationMode(.middle)
                    .font(.system(size:12,weight:.medium)).help(link.label)
                Spacer()
                if fetching == link {
                    ProgressView().controlSize(.small)
                    Button("Stop",action:stopFetch)
                } else {
                    Button(failures[link] == nil ? "Fetch" : "Retry") { fetch(link) }
                        .disabled(client != nil).help("Read only this link via " + link.app.command)
                }
            }.controlSize(.small)
            if let failure = failures[link] {
                Text(failure).font(.caption).foregroundStyle(Ink.coral).fixedSize(horizontal:false,vertical:true)
            }
        }.padding(10).background(.white.opacity(0.045),in:RoundedRectangle(cornerRadius:9))
    }

    private func refresh() {
        guard client == nil else { return }
        running?.cancel()
        let job = CodexRun(), scope = review.scope
        let automatic = search.trimmed.isEmpty
        let query = automatic ? review.query : search.trimmed
        running = job
        searched = search.trimmed
        expanded = nil
        DispatchQueue.global(qos:.userInitiated).async {
            let result = Result { try scope.preview(query:query,automatic:automatic,check:job.checkCancellation) }
            RunLoop.main.perform(inModes:[.default,.modalPanel]) {
                guard running === job else { return }
                running = nil
                switch result {
                case .success(let data):
                    selection.update(data)
                case .failure:
                    selection.update(.init(notices:["Search failed. Go back or continue without files."]))
                }
            }
        }
    }

    private func item(_ file: ClaudeSource) -> some View {
        let checked = selection.checked.contains(file.id)
        let open = expanded == file.id
        return HStack(alignment:.top,spacing:10) {
            Toggle(file.label,isOn:Binding(get:{ checked },set:{ on in
                selection.set(file,included:on)
            })).labelsHidden().toggleStyle(.checkbox).tint(Ink.accent)
                .disabled(!checked && selection.checked.count >= ClaudeScope.ReviewSelection.limit).accessibilityLabel(file.label)
            VStack(alignment:.leading,spacing:5) {
                Button { expanded = open ? nil : file.id } label: {
                    HStack {
                        Text(verbatim:file.label).font(.system(size:13,weight:.semibold))
                            .foregroundStyle(checked ? Ink.active : Ink.text).lineLimit(1).truncationMode(.middle)
                        Spacer()
                        Image(systemName:open ? "chevron.up" : "chevron.down").font(.caption).foregroundStyle(Ink.secondary)
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain).help(open ? "Collapse" : "Review the exact text to include")
                Text(verbatim:file.text).font(.system(size:12)).foregroundStyle(Ink.secondary)
                    .lineLimit(open ? nil : 1).fixedSize(horizontal:false,vertical:true)
                    .frame(maxWidth:.infinity,alignment:.leading).textSelection(.enabled)
            }
        }
        .padding(10).background(checked ? Ink.active.opacity(0.08) : .white.opacity(0.045),in:RoundedRectangle(cornerRadius:9))
    }

    private var contextLabel: String {
        var labels = [review.input.selectedSkill?.id ?? "Ask Claude"]
        if let folder = review.scope.folder { labels.append(folder.lastPathComponent) }
        if screen { labels.insert("Full screen on",at:0) }
        return labels.joined(separator:" · ")
    }

    var body: some View {
        VStack(spacing:0) {
            VStack(alignment:.leading,spacing:9) {
                HStack {
                    Label("Review for Claude",systemImage:"doc.text.magnifyingglass")
                        .font(.system(size:15,weight:.semibold)).fixedSize()
                    Spacer()
                    Text(verbatim:contextLabel).font(.caption).lineLimit(1).truncationMode(.middle)
                        .foregroundStyle(screen ? Ink.coral : Ink.secondary)
                }
                HStack(spacing:6) {
                    Text(review.scope.links.isEmpty ? "Only checked sources are shared." :
                         "Fetch previews locally. Check to share with Claude.")
                        .foregroundStyle(Ink.secondary)
                    Spacer(minLength:0)
                    Text(compact ? "Press ⌘↩ to run" : "Press ⌘↩ to preview")
                        .fontWeight(.semibold).foregroundStyle(Ink.accent).fixedSize()
                        .accessibilityLabel(compact ? "Press Command Return to run" : "Press Command Return to preview")
                }.font(.system(size:12))
                if review.input.sourceText.contains("https://") || review.input.sourceText.contains("http://") {
                    Text("The original URL stays in your prompt even if you skip the excerpt.")
                        .font(.caption).foregroundStyle(Ink.secondary)
                }
                if review.scope.folder != nil {
                    HStack {
                        TextField("Search folder by keyword or filename",text:$search)
                            .textFieldStyle(.roundedBorder).onSubmit(refresh)
                        Button("Search",action:refresh).controlSize(.small).disabled(client != nil)
                    }
                }
            }.padding(16)
            Rule()
            ScrollView {
                VStack(alignment:.leading,spacing:6) {
                    if running != nil {
                        HStack { ProgressView().controlSize(.small); Text("Searching locally…") }
                    } else {
                        ForEach(review.scope.links) { link in
                            if let source = selection.preview.sources.first(where:{ $0.link == link }) {
                                item(source)
                            } else { appRow(link) }
                        }
                        ForEach(selection.preview.notices,id:\.self) { message in
                            Text(message).foregroundStyle(Ink.coral).font(.caption)
                        }
                        ForEach(selection.preview.sources.filter { $0.kind != .app }) { item($0) }
                    }
                }.frame(maxWidth:.infinity,alignment:.leading).padding(12)
            }.frame(minHeight:136,maxHeight:compact ? 202 : .infinity)
            ActionBar(busy:false,label:selection.checked.isEmpty ? "No excerpts attached" : "\(selection.checked.count) of \(ClaudeScope.ReviewSelection.limit) selected") {
                Button(action:back) { CommandLabel("Back","esc") }.buttonStyle(QuietButton()).keyboardShortcut(.cancelAction)
                Button {
                    guard !submitted else { return }
                    submitted = true
                    approve(selection.approved)
                } label: {
                    CommandLabel(compact ? "Run & Replace" : "Preview","⌘ ↩")
                }.buttonStyle(LaunchButton()).keyboardShortcut(.return,modifiers:.command)
                    .accessibilityHint(compact ? "Press Command Return to run and replace the selection." : "Press Command Return to preview the result.")
                    .disabled(submitted || client != nil || running != nil || search.trimmed != searched)
            }
        }
        .onAppear(perform:refresh)
        .onDisappear { stopFetch(); running?.cancel(); running = nil }
    }
}
