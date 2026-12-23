import SwiftUI
import AppKit

// Shared silhouette for the app tile, in-app mark and monochrome status item.
struct PromptCastMark: View {
    var template = false

    var body: some View {
        Canvas { c, size in
            let side = min(size.width, size.height)
            c.scaleBy(x:side / 100, y:side / 100)
            let small = side < 35
            func gradient(_ colors: [Int], _ start: CGPoint, _ end: CGPoint) -> GraphicsContext.Shading {
                .linearGradient(Gradient(colors:colors.map { Color(hex:$0) }), startPoint:start, endPoint:end)
            }
            var head = Path()
            head.move(to:CGPoint(x:4,y:52))
            head.addCurve(to:CGPoint(x:8,y:12), control1:CGPoint(x:4,y:40), control2:CGPoint(x:5,y:24))
            head.addQuadCurve(to:CGPoint(x:16,y:9), control:CGPoint(x:10,y:5))
            head.addLine(to:CGPoint(x:36,y:23))
            head.addQuadCurve(to:CGPoint(x:64,y:23), control:CGPoint(x:50,y:20))
            head.addLine(to:CGPoint(x:84,y:9))
            head.addQuadCurve(to:CGPoint(x:92,y:12), control:CGPoint(x:90,y:5))
            head.addCurve(to:CGPoint(x:96,y:52), control1:CGPoint(x:95,y:24), control2:CGPoint(x:96,y:40))
            head.addCurve(to:CGPoint(x:50,y:92), control1:CGPoint(x:98,y:83), control2:CGPoint(x:78,y:92))
            head.addCurve(to:CGPoint(x:4,y:52), control1:CGPoint(x:22,y:92), control2:CGPoint(x:2,y:83))
            head.closeSubpath()
            if template {
                c.fill(head,with:.color(.black))
                c.blendMode = .destinationOut
            } else {
                c.fill(head,with:gradient([0xffffff,0xe8e2ff,0xb29cff,0x795ae0], CGPoint(x:34,y:8), CGPoint(x:58,y:93)))
                if !small {
                    c.stroke(head,with:.color(.white.opacity(0.64)), lineWidth:1)
                    for flip in [false,true] {
                        var ear = c
                        if flip { ear.translateBy(x:100,y:0); ear.scaleBy(x:-1,y:1) }
                        var inset = Path()
                        inset.move(to:CGPoint(x:12,y:34))
                        inset.addQuadCurve(to:CGPoint(x:15,y:17),control:CGPoint(x:12,y:18))
                        inset.addLine(to:CGPoint(x:29,y:26))
                        inset.addQuadCurve(to:CGPoint(x:12,y:34),control:CGPoint(x:20,y:28))
                        ear.fill(inset,with:gradient([0xff98bc,0xae72ef],CGPoint(x:12,y:18),CGPoint(x:25,y:33)))
                    }
                }
                let visor = Path(roundedRect:CGRect(x:11,y:32,width:78,height:51),cornerRadius:24,style:.continuous)
                c.fill(visor,with:gradient([0x483279,0x151232,0x21194c],CGPoint(x:30,y:31),CGPoint(x:50,y:85)))
                c.stroke(visor,with:.color(Color(hex:0x7053ca)),lineWidth:1.4)
            }
            let eyes = Color(hex:0x7ffff3)
            for x: CGFloat in [33,67] {
                let w: CGFloat = template ? 13 : small ? 11 : 9
                let eye = Path(roundedRect:CGRect(x:x-w/2,y:small ? 44 : 45,width:w,height:small ? 23 : 20),cornerRadius:w/2)
                if !small && !template {
                    var glow = c
                    glow.addFilter(.blur(radius:5))
                    glow.fill(eye,with:.color(eyes.opacity(0.7)))
                }
                c.fill(eye,with:.color(eyes))
            }
            if !small && !template {
                var smile = Path()
                smile.move(to:CGPoint(x:43,y:65))
                smile.addQuadCurve(to:CGPoint(x:50,y:64),control:CGPoint(x:47,y:70))
                smile.addQuadCurve(to:CGPoint(x:57,y:65),control:CGPoint(x:53,y:70))
                c.stroke(smile,with:.color(eyes),style:StrokeStyle(lineWidth:2.5,lineCap:.round))
            }
        }
        .aspectRatio(1, contentMode:.fit)
        .accessibilityHidden(true)
    }

    @MainActor static func menuIcon() -> NSImage? {
        let renderer = ImageRenderer(content:PromptCastMark(template:true).frame(width:19,height:19))
        renderer.scale = 2
        guard let image = renderer.nsImage else { return nil }
        image.isTemplate = true
        image.accessibilityDescription = "PromptCast"
        return image
    }
}

extension Color {
    init(hex: Int) {
        self.init(red: Double(hex >> 16 & 255)/255, green: Double(hex >> 8 & 255)/255, blue: Double(hex & 255)/255)
    }
}
