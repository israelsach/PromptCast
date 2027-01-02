import SwiftUI
import AppKit

struct ActionIcon: View {
    let id: String
    private var style: (String, Int, Int) {
        switch id.components(separatedBy:" · ").first ?? id {
        case Transform.asPrompt: return ("sparkles",0x33c8d5,0x327ada)
        case "text-refinement": return ("wand.and.stars",0xb698ff,0x7042ea)
        case "slack-message-composer": return ("bubble.left.and.text.bubble.right.fill",0xffad78,0xe05471)
        case "user-story-refiner": return ("person.text.rectangle",0x5cd9b5,0x1a9185)
        case "presentations","pptx": return ("rectangle.on.rectangle",0xffa080,0xd34853)
        case "spreadsheets","xlsx","excel-live-control": return ("tablecells",0x4fcfa8,0x147f72)
        case "pdf","view-pdf": return ("doc.richtext",0xfc93a3,0xcc4264)
        case "morning","schedule": return ("clock",0xffc66e,0xd2741c)
        case "text-refiner": return ("pencil.line",0xb698ff,0x7042ea)
        case let name where name.contains("slide"): return ("rectangle.on.rectangle",0xf296c8,0xac4bcf)
        case let name where name.contains("doc"): return ("doc.text",0x7db3ff,0x4460d6)
        default: return ("bolt.fill",0x969cbc,0x596283)
        }
    }
    var body: some View {
        let (icon,a,b) = style
        Image(systemName:icon).font(.system(size:14,weight:.medium)).foregroundStyle(.white)
            .frame(width:27,height:27)
            .background(LinearGradient(colors:[Color(hex:a),Color(hex:b)],startPoint:.topLeading,endPoint:.bottomTrailing),
                        in:RoundedRectangle(cornerRadius:7))
            .overlay(RoundedRectangle(cornerRadius:7).strokeBorder(.white.opacity(0.22)))
            .accessibilityHidden(true)
    }
}

// Keep arrow keys in the palette while the native field handles text input and IMEs.
private struct Search: NSViewRepresentable {
    @Binding var query: String
    let move: (Int) -> Void
    let enter: () -> Void
    let escape: () -> Void
    final class Coordinator: NSObject, NSTextFieldDelegate {
        var owner: Search
        init(_ owner: Search) { self.owner = owner }
        func controlTextDidChange(_ note: Notification) {
            if let field = note.object as? NSTextField { owner.query = field.stringValue }
        }
        func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            guard !textView.hasMarkedText() else { return false }
            switch NSStringFromSelector(selector) {
            case "moveDown:": owner.move(1)
            case "moveUp:": owner.move(-1)
            case "insertNewline:": owner.enter()
            case "cancelOperation:": owner.escape()
            default: return false
            }
            return true
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeNSView(context: Context) -> NSTextField {
        let field = NSTextField()
        field.isBezeled = false
        field.drawsBackground = false
        field.focusRingType = .none
        field.usesSingleLineMode = true
        field.lineBreakMode = .byClipping
        field.font = .systemFont(ofSize:16)
        field.placeholderAttributedString = NSAttributedString(string:"Search actions…",attributes:[.foregroundColor:NSColor(Ink.faint),.font:NSFont.systemFont(ofSize:16)])
        field.setAccessibilityLabel("Search actions")
        field.delegate = context.coordinator
        field.setContentCompressionResistancePriority(.defaultLow, for:.horizontal)
        DispatchQueue.main.async { field.window?.makeFirstResponder(field) }
        return field
    }
    func updateNSView(_ field: NSTextField, context: Context) {
        context.coordinator.owner = self
        if field.stringValue != query { field.stringValue = query }
    }
}

struct CommandList: View {
    @Binding var mode: String
    @Binding var query: String
    let rows: [String]
    var skills: [Skill] = []
    var source: NSRunningApplication?
    var selection: String?
    let commit: () -> Void
    let cancel: () -> Void
    var phase: SkillLoader.Phase = .ready
    let refresh: () -> Void
    @State private var hovered: String?

    private func move(_ delta: Int) {
        if let next = Commands.step(mode, by:delta, in:rows) { mode = next }
    }

    var body: some View {
        VStack(spacing:0) {
            HStack(spacing:12) {
                Image(systemName:"magnifyingglass").font(.system(size:16,weight:.medium)).foregroundStyle(Ink.accent)
                Search(query:$query,move:move,enter:{ if rows.contains(mode) { commit() } },escape:cancel)
                if selection != nil { ProviderButton() }
                if let icon = source?.icon { Image(nsImage:icon).resizable().frame(width:19,height:19) }
                Text(selection == nil ? "Choose action" : source?.localizedName ?? "Selected text")
                    .font(.system(size:12,weight:.medium)).lineLimit(1).foregroundStyle(Ink.secondary)
                    .frame(maxWidth:125,alignment:.trailing)
            }.padding(.horizontal,16).frame(height:46)
            Rule()
            if let selection {
                HStack(alignment:.top,spacing:12) {
                    Image(systemName:"quote.opening").foregroundStyle(Ink.accent)
                    ScrollView {
                        Text(verbatim:selection).font(.system(size:13)).lineSpacing(2)
                            .textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)
                    }.frame(height:38)
                }.foregroundStyle(Ink.secondary).padding(.horizontal,16).padding(.top,10)
            }
            HStack(spacing:4) {
                Text("ACTIONS").subheading()
                if phase == .ready {
                    Button(action:refresh) {
                        Image(systemName:"arrow.clockwise").font(.system(size:12,weight:.medium))
                            .frame(width:22,height:24).contentShape(Rectangle())
                    }.buttonStyle(.plain).foregroundStyle(Ink.secondary)
                        .accessibilityLabel("Refresh skills").help("Refresh skills (⌘R)").keyboardShortcut("r")
                }
                if !query.isEmpty {
                    Text("·  Esc clears the filter first").font(.system(size:11))
                } else if Provider.current == .claude {
                    Text("·  Writing instructions only · No scripts or tools").font(.system(size:11))
                }
                Spacer()
                KeyHint("↑")
                KeyHint("↓")
                Text("Navigate").font(.system(size:11.5)).padding(.leading,2)
            }.foregroundStyle(Ink.faint).padding(.horizontal,16).frame(height:30)
            if phase != .ready {
                SkillStatus(phase:phase, retry:refresh)
            }
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing:2) {
                        ForEach(rows,id:\.self) { id in row(id).id(id) }
                    }.padding(.horizontal,10)
                }
                .overlay {
                    if rows.isEmpty && phase == .ready { Label("No matching actions",systemImage:"magnifyingglass").foregroundStyle(Ink.secondary) }
                }
                .onChange(of:rows,initial:true) {
                    if phase == .ready, !mode.isEmpty, !rows.contains(mode), let first = rows.first { mode = first }
                    proxy.scrollTo(mode)
                }
                .onChange(of:mode) { proxy.scrollTo(mode) }
            }
            .frame(minHeight:142,maxHeight:selection == nil ? .infinity : 142)
        }
    }

    private func row(_ id: String) -> some View {
        let active = id == mode
        let prompt = id == Transform.asPrompt
        let name = id.components(separatedBy:" · ").first ?? id
        let title = Commands.title(name)
        let sourceLabel = prompt && selection != nil ? "Use selection as prompt" : Commands.sourceLabel(id, among:skills)
        return Button {
            mode = id
            if selection == nil { commit() }
        } label: {
            HStack(spacing:11) {
                ActionIcon(id:id).scaleEffect(0.84).frame(width:23)
                Text(title).font(.system(size:13,weight:active ? .semibold : .regular)).lineLimit(1).layoutPriority(1)
                Spacer()
                Text(sourceLabel).font(.system(size:11.5)).lineLimit(1).truncationMode(.middle)
                    .frame(maxWidth:200,alignment:.trailing)
                    .foregroundStyle(active ? Ink.accent : Ink.faint)
                if active { Image(systemName:"checkmark").font(.system(size:12,weight:.bold)).foregroundStyle(Ink.accent) }
            }
            .padding(.horizontal,12).frame(height:34)
            .background {
                RoundedRectangle(cornerRadius:9)
                    .fill(active ? Color(hex:0x9478ff).opacity(0.21) : .white.opacity(hovered == id ? 0.07 : 0))
                    .overlay(RoundedRectangle(cornerRadius:9).strokeBorder(Ink.accent.opacity(active ? 0.2 : 0)))
            }
            .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityLabel(title + ", " + sourceLabel)
            .help(prompt ? "Run your own prompt in " + Provider.current.rawValue : (skills.first(where: { $0.id == id })?.file.path ?? id))
            .accessibilityAddTraits(active ? .isSelected : [])
            .onHover { inside in if inside { hovered = id } else if hovered == id { hovered = nil } }
    }
}

struct SkillStatus: View {
    let phase: SkillLoader.Phase
    let retry: () -> Void
    var body: some View {
        HStack(spacing:8) {
            if phase == .loading {
                ProgressView().controlSize(.small)
                Text("Loading skills…")
            } else {
                Image(systemName:"exclamationmark.triangle")
                Text("Skills unavailable. You can still use Ask.")
                Spacer()
                Button("Retry",action:retry).buttonStyle(.link)
            }
            Spacer(minLength:0)
        }.font(.system(size:12)).foregroundStyle(phase == .loading ? Ink.secondary : Ink.coral)
            .padding(.horizontal,18).frame(height:32)
    }
}
