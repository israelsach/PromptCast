import SwiftUI

// A small keyboard companion. Each loop has a typing burst, a glance, and a blink.
struct WorkingPet: View {
    let activity: WorkActivity
    var compact = false
    var demo = false
    let stop: () -> Void
    @Environment(\.accessibilityReduceMotion) private var reduce
    @State private var hovered = false
    @State private var start = Date()

    var body: some View {
        if compact {
            HStack(spacing:3) {
                TimelineView(.periodic(from:.now,by:0.5)) { _ in
                    HStack(spacing:4) {
                        Text(activity.stage.rawValue).lineLimit(1).minimumScaleFactor(0.8)
                        Spacer(minLength:0)
                        Text("\(activity.elapsed)s").monospacedDigit().fixedSize()
                    }.font(.system(size:12,weight:.semibold,design:.rounded)).foregroundStyle(.white)
                }.frame(height:30).overlay(DragHandle()).accessibilityHint("Drag the label to move progress.")
                stopButton
            }
            .padding(.leading,11).padding(.trailing,3)
            .frame(width:Placement.chipSize.width,height:Placement.chipSize.height)
            .background(Color(hex:0x25243b),in:Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.45)).allowsHitTesting(false))
            .fixedSize().ignoresSafeArea()
        } else { fullPet }
    }

    private var fullPet: some View {
        HStack(spacing:2) {
            TimelineView(.animation(minimumInterval:1.0/24,paused:reduce)) { tick in
                let time = reduce ? 0.0 : tick.date.timeIntervalSince(start)
                Canvas { ctx, _ in drawCat(&ctx, time) }
                    .frame(width:78,height:68)
                    .shadow(color:.black.opacity(0.65),radius:1,y:1)
                    .shadow(color:.black.opacity(0.25),radius:3,y:2)
            }.accessibilityHidden(true)
            // Keep time and status readable when animation is disabled. Only glyphs cast a shadow.
            TimelineView(.periodic(from:.now,by:0.25)) { _ in
                let stage = activity.stage.rawValue
                let seconds = activity.elapsed
                VStack(alignment:.leading,spacing:2) {
                    Text(stage).font(.system(size:13,weight:.bold,design:.rounded))
                    Text("\(demo ? "Demo" : activity.provider.rawValue) · \(seconds)s")
                        .font(.system(size:11,weight:.semibold,design:.rounded)).monospacedDigit()
                }
                .lineLimit(1).minimumScaleFactor(0.85)
                .foregroundStyle(.white)
                .shadow(color:.black,radius:0.8)
                .shadow(color:.black,radius:0.9)
                .shadow(color:.black,radius:1,y:0.6)
                .frame(width:92,alignment:.leading)
                .accessibilityElement(children:.combine)
            }
            stopButton
        }
        .frame(width:Placement.petSize.width,height:Placement.petSize.height)
        .fixedSize().ignoresSafeArea()
    }

    private var stopButton: some View {
        Button(action:stop) {
            Image(systemName:"xmark").font(.system(size:10,weight:.bold))
                .foregroundStyle(.white)
                .frame(width:20,height:20)
                .background(hovered ? Color(hex:0x7052ce) : Color(hex:0x25243b).opacity(0.88),in:Circle())
                .overlay(Circle().strokeBorder(.white.opacity(0.65)))
                .frame(width:26,height:26).contentShape(Rectangle())
        }.buttonStyle(.plain).keyboardShortcut(.cancelAction)
            .onHover { hovered = $0 }.accessibilityLabel("Stop").help("Stop (Esc)")
    }

    private func drawCat(_ c: inout GraphicsContext, _ t: Double) {
        let ink = Color(hex:0x181839)
        let shell = [Color(hex:0xf0eaff),Color(hex:0xb8a3ff),Color(hex:0x7461df)]
        let cyan = Color(hex:0x7cffff)
        let rose = Color(hex:0xff99cb)
        let phase = t.truncatingRemainder(dividingBy:4.6)
        let rest = phase > 3.65
        let beat: CGFloat = rest ? 0 : sin(t * 15)
        let lift: CGFloat = rest ? -1.6 : 0.55 * sin(t * 7.5) + 0.45 * abs(beat)
        let blink: CGFloat = abs(phase - 3.6) < 0.08 ? 0.13 : 1

        func box(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat,_ r:CGFloat) -> Path {
            Path(roundedRect:CGRect(x:x,y:y,width:w,height:h),cornerRadius:r)
        }
        func paint(_ path:Path,_ colors:[Color]) -> GraphicsContext.Shading {
            let b = path.boundingRect
            return .linearGradient(Gradient(colors:colors),startPoint:b.origin,endPoint:CGPoint(x:b.midX,y:b.maxY))
        }
        func line(_ a:CGPoint,_ b:CGPoint,_ control:CGPoint) -> Path {
            var path = Path()
            path.move(to:a)
            path.addQuadCurve(to:b,control:control)
            return path
        }
        // Sweeping tail and a small jacket.
        var tail = Path()
        tail.move(to:CGPoint(x:48,y:53))
        tail.addCurve(to:CGPoint(x:68+3*sin(t*3),y:34+3*cos(t*3)),
                      control1:CGPoint(x:74,y:59),control2:CGPoint(x:62,y:36))
        c.stroke(tail,with:paint(tail,shell),style:StrokeStyle(lineWidth:6,lineCap:.round))
        let body = box(21,37,31,23,11)
        c.fill(body,with:paint(body,[Ink.accent,Color(hex:0x6652c8)]))
        c.fill(box(32,44,9,9,4),with:.color(cyan))
        var face = c
        face.translateBy(x:0,y:lift)
        // Ears tilt in opposite directions during the pause.
        for side: CGFloat in [-1,1] {
            var ear = face
            ear.translateBy(x:36 + side*15,y:19)
            ear.rotate(by:.degrees(side * (rest ? 10 : 3)))
            var path = Path()
            path.move(to:CGPoint(x:-9,y:4))
            path.addLine(to:CGPoint(x:0,y:-11))
            path.addQuadCurve(to:CGPoint(x:4,y:-11),control:CGPoint(x:2,y:-15))
            path.addLine(to:CGPoint(x:9,y:6))
            path.closeSubpath()
            ear.scaleBy(x:side,y:1)
            ear.fill(path,with:paint(path,shell))
            ear.scaleBy(x:0.58,y:0.66)
            ear.fill(path,with:.color(rose))
        }
        let head = box(11,13,50,34,15)
        face.fill(head,with:paint(head,shell))
        face.stroke(head,with:.color(.white.opacity(0.55)),lineWidth:0.7)
        let visor = box(15,18,42,25,11)
        face.fill(visor,with:paint(visor,[Color(hex:0x382c65),ink,Color(hex:0x242052)]))
        face.stroke(visor,with:.color(Color(hex:0x6554b8)),lineWidth:1)
        for side: CGFloat in [-1,1] {
            let x = 36+side*9 + (rest ? 2 : sin(t*2)*0.75)
            let y: CGFloat = rest ? 28 : 30
            let eye = box(x-2.4,y-3.8*blink,4.8,7.6*blink,2.4)
            var glow = face
            glow.addFilter(.blur(radius:3))
            glow.fill(eye,with:.color(cyan))
            face.fill(eye,with:.color(cyan))
            face.fill(box(34+side*14,34,4,1.8,1),with:.color(rose))
            let smile = line(CGPoint(x:36,y:34), CGPoint(x:36+side*3.2,y:34.6), CGPoint(x:36+side*1.6,y:37))
            face.stroke(smile,with:.color(cyan),style:StrokeStyle(lineWidth:1.25,lineCap:.round))
        }
        // Backlit keyboard with independently tapping paws.
        let keyboard = box(10,53,52,10,4)
        c.fill(keyboard,with:paint(keyboard,[Color(hex:0x7162ab),ink]))
        c.fill(box(13,61,46,1.4,0.7),with:.color(cyan.opacity(0.8)))
        for i in 0..<8 {
            let key = box(13+CGFloat(i)*6,55,4,2.2,1)
            c.fill(key,with:.color(i == (beat > 0 ? 5 : 2) ? cyan : Ink.accent))
        }
        for side: CGFloat in [-1,1] {
            let tap: CGFloat = max(0,side*beat)
            let paw = box(30+side*10,47+tap*3.3,12,8,4)
            c.fill(paw,with:paint(paw,[.white,Ink.accent]))
            c.stroke(paw,with:.color(ink.opacity(0.32)),lineWidth:0.65)
        }
    }
}

// Keep drag handling off the Stop button, including in nonactivating panels.
private struct DragHandle: NSViewRepresentable {
    final class Handle: NSView {
        override func resetCursorRects() { addCursorRect(bounds,cursor:.openHand) }
        override func mouseDown(with event: NSEvent) { window?.performDrag(with:event) }
    }
    func makeNSView(context: Context) -> Handle {
        let handle = Handle()
        handle.toolTip = "Drag to move"
        return handle
    }
    func updateNSView(_ view: Handle, context: Context) {}
}
