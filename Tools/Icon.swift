import SwiftUI
import AppKit

@main struct BuildIcon {
    @MainActor static func main() throws {
        let directory = URL(fileURLWithPath: CommandLine.arguments[1])
        for base in [16, 32, 128, 256, 512] {
            for scale in [1, 2] {
                let side = CGFloat(base * scale)
                let tile = RoundedRectangle(cornerRadius: side * 0.19, style: .continuous)
                let content = ZStack {
                    tile.fill(LinearGradient(colors:[Color(hex:0x8766ec),Color(hex:0x3b278a),Color(hex:0x140f38)],startPoint:.topLeading,endPoint:.bottomTrailing))
                        .overlay(tile.strokeBorder(.white.opacity(0.16),lineWidth:side*0.007))
                        .frame(width:side*0.84,height:side*0.84).shadow(color:.black.opacity(0.26),radius:side*0.025,y:side*0.025)
                    PromptCastMark().frame(width: side*0.69, height:side*0.69)
                        .shadow(color:Color(hex:0x110835).opacity(0.56),radius:side*0.03,y:side*0.028)
                }.frame(width:side,height:side)
                let renderer = ImageRenderer(content:content)
                guard let image = renderer.cgImage, let data = NSBitmapImageRep(cgImage:image).representation(using:.png,properties:[:]) else { throw CocoaError(.fileWriteUnknown) }
                let name = "icon_\(base)x\(base)" + (scale == 2 ? "@2x" : "") + ".png"
                try data.write(to:directory.appendingPathComponent(name))
            }
        }
    }
}
