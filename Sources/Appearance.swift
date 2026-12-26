import AppKit
import SwiftUI

enum Ink {
    static let text = Color(hex:0xf5f4fc)
    static let secondary = Color(hex:0xb6b5c5)
    static let faint = Color(hex:0x9797ac)
    static let accent = Color(hex:0xc1b4ff)
    static let line = Color.white.opacity(0.10)
    static let active = Color(hex:0x9af1d4)
    static let coral = Color(hex:0xffb08d)
}

private struct Frost: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .hudWindow
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }
    func updateNSView(_ view: NSVisualEffectView, context: Context) {}
}

private struct Glass: ViewModifier {
    let radius: CGFloat
    @Environment(\.accessibilityReduceTransparency) private var opaque
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius:radius, style:.continuous)
        content
            .foregroundStyle(Ink.text)
            .tint(Ink.accent)
            .background {
                ZStack {
                    if !opaque { Frost() }
                    Color(hex:0x16161e).opacity(opaque ? 1 : 0.85)
                    RadialGradient(colors:[Color(hex:0x7051c0).opacity(0.19),.clear],
                                   center:.topLeading,startRadius:0,endRadius:360)
                    RadialGradient(colors:[Color(hex:0x415aa4).opacity(0.16),.clear],
                                   center:.topTrailing,startRadius:0,endRadius:320)
                }
            }
            .clipShape(shape)
            .overlay(shape.strokeBorder(LinearGradient(colors:[.white.opacity(0.33),.white.opacity(0.11),.white.opacity(0.2)],
                                                       startPoint:.topLeading,endPoint:.bottomTrailing),lineWidth:1).allowsHitTesting(false))
            .environment(\.colorScheme,.dark)
            .ignoresSafeArea()
    }
}

extension View {
    func glass(radius: CGFloat = 18) -> some View { modifier(Glass(radius:radius)) }
    func subheading() -> some View { font(.system(size:11,weight:.semibold)).tracking(0.65).foregroundStyle(Ink.faint) }
}

extension NSWindow {
    func stylePromptCastWindow() {
        appearance = NSAppearance(named:.darkAqua)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        titlebarSeparatorStyle = .none
    }
}

struct Rule: View {
    var body: some View { Rectangle().fill(Ink.line).frame(height:1) }
}

struct KeyHint: View {
    let key: String
    init(_ key: String) { self.key = key }
    var body: some View {
        Text(key).font(.system(size:11.5, weight:.medium))
            .lineLimit(1).padding(.horizontal,5).frame(minWidth:20,minHeight:19)
            .background(.white.opacity(0.085),in:RoundedRectangle(cornerRadius:4))
            .overlay(RoundedRectangle(cornerRadius:4).strokeBorder(.white.opacity(0.08)))
            .accessibilityHidden(true)
    }
}

struct QuietButton: ButtonStyle {
    @Environment(\.isEnabled) var enabled
    func makeBody(configuration: Configuration) -> some View {
        QuietLabel(content:configuration.label, pressed:configuration.isPressed)
            .opacity(enabled ? 1 : 0.5)
    }
    private struct QuietLabel: View {
        let content: ButtonStyleConfiguration.Label
        let pressed: Bool
        @State private var hovered = false
        var body: some View {
            content.font(.system(size:12.5,weight:.medium))
                .foregroundStyle(hovered ? Ink.text : Ink.secondary)
                .padding(.horizontal,7).frame(height:30)
                .background(.white.opacity(pressed ? 0.15 : hovered ? 0.08 : 0),in:RoundedRectangle(cornerRadius:7))
                .contentShape(Rectangle()).onHover { hovered = $0 }
        }
    }
}

struct LaunchButton: ButtonStyle {
    @Environment(\.isEnabled) var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.font(.system(size:13,weight:.semibold))
            .foregroundStyle(enabled ? .white : Ink.secondary)
            .padding(.horizontal,13).frame(height:33)
            .background {
                RoundedRectangle(cornerRadius:9,style:.continuous)
                    .fill(LinearGradient(colors:enabled ? [Color(hex:0x8965f7),Color(hex:0x6555d7)] :
                                                        [Color(hex:0x46425f),Color(hex:0x35324b)],startPoint:.topLeading,endPoint:.bottomTrailing))
                    .shadow(color:.purple.opacity(enabled ? 0.24 : 0),radius:9,y:2)
            }
            .overlay(RoundedRectangle(cornerRadius:9,style:.continuous).strokeBorder(.white.opacity(enabled ? 0.25 : 0.1)))
            .brightness(configuration.isPressed ? -0.10 : 0)
    }
}

struct CommandLabel: View {
    let title: String
    let keys: String
    init(_ title:String,_ keys:String) { self.title = title; self.keys = keys }
    var body: some View {
        HStack(spacing:7) {
            Text(title).lineLimit(1)
            KeyHint(keys)
        }.fixedSize()
    }
}

struct ActionBar<Content: View>: View {
    var busy: Bool
    var label = "PromptCast"
    @ViewBuilder let content: () -> Content
    var body: some View {
        VStack(spacing:0) {
            Rule()
            HStack(spacing:9) {
                if busy {
                    ProgressView().controlSize(.small).frame(width:22)
                    Text("Working in " + Provider.current.rawValue + "…").font(.system(size:13,weight:.medium)).foregroundStyle(Ink.accent)
                } else {
                    PromptCastMark().frame(width:23,height:23)
                    Text(label).font(.system(size:13,weight:.semibold)).foregroundStyle(Ink.secondary)
                }
                Spacer(minLength:6)
                content()
            }.padding(.leading,14).padding(.trailing,12).frame(height:46)
                .background(.black.opacity(0.13))
        }
    }
}

struct LinkDisclosure: View {
    let changes: Links.Changes
    @State private var expanded = false

    var body: some View {
        VStack(alignment:.leading,spacing:6) {
            HStack {
                Image(systemName:"exclamationmark.triangle.fill")
                Text(verbatim:changes.summary).lineLimit(2).truncationMode(.middle)
                Spacer(minLength:2)
                if !changes.overflow {
                    Button { expanded.toggle() } label: {
                        CommandLabel(expanded ? "Hide links" : "Review links","⌘ L")
                    }.buttonStyle(QuietButton()).keyboardShortcut("l")
                        .accessibilityHint("Command L toggles the complete list of changed destinations.")
                }
            }.foregroundStyle(Ink.coral)
            if expanded {
                ScrollView {
                    Text(verbatim:changes.entries.joined(separator:"\n\n"))
                        .font(.system(size:12,design:.monospaced)).textSelection(.enabled)
                        .frame(maxWidth:.infinity,alignment:.leading).padding(8)
                }.frame(height:134).background(.black.opacity(0.18),in:RoundedRectangle(cornerRadius:8))
            }
        }.font(.system(size:12.5)).padding(.horizontal,18).padding(.bottom,8)
    }
}

struct AlertLine: View {
    let text: String
    var body: some View {
        Label(text,systemImage:"exclamationmark.triangle.fill")
            .font(.system(size:12.5)).foregroundStyle(Ink.coral).fixedSize(horizontal:false,vertical:true)
            .frame(maxWidth:.infinity,alignment:.leading).padding(.horizontal,20).padding(.bottom,12)
    }
}

// Layered contours are drawn at the window's native scale, behind the empty field.
struct Signal: View {
    var body: some View {
        Canvas { ctx, size in
            let colors = [Color(hex:0x6998ff),Color(hex:0x7d6bff),Color(hex:0xd187ff),Color(hex:0x8de5fa)]
            let paint = GraphicsContext.Shading.linearGradient(Gradient(colors:colors),startPoint:.zero,endPoint:CGPoint(x:size.width,y:0))
            for n in 0..<32 {
                let t: Double = Double(n)/31.0
                var path = Path()
                for x in 0...140 {
                    let u: Double = Double(x)/140.0
                    let offset: Double = 0.8 + t*2.1
                    let a: Double = sin(u*6.6 + offset)
                    let b: Double = cos(u*10.5 - 2.2*t)
                    let y: Double = 0.53 + (0.21*a + 0.105*b + 0.24*(t-0.5)) * (0.6 + u*0.6)
                    let point = CGPoint(x:u*size.width,y:y*size.height)
                    if x == 0 { path.move(to:point) } else { path.addLine(to:point) }
                }
                ctx.opacity = 0.32 * (0.3 + t*0.7)
                ctx.stroke(path,with:paint,lineWidth:n == 31 ? 1.2 : 0.65)
            }
        }
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}
