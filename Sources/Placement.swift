import AppKit
import ApplicationServices

// AX uses a top-left origin on the primary display. AppKit uses bottom-left.
struct Placement {
    let anchor: CGRect
    let visible: CGRect

    static func appKitRect(_ rect: CGRect, primaryTop: CGFloat) -> CGRect {
        CGRect(x:rect.minX, y:primaryTop - rect.maxY, width:rect.width, height:rect.height)
    }

    init(anchor: CGRect, visible: CGRect) {
        self.anchor = anchor
        self.visible = visible.insetBy(dx:8, dy:8)
    }

    static func near(_ selection: Selection?) -> Placement? {
        let screens = NSScreen.screens
        guard let primary = screens.first else { return nil }
        let mouse = NSEvent.mouseLocation
        if let bounds = selectionBounds(selection) {
            let rect = appKitRect(bounds,primaryTop:primary.frame.maxY)
            let matches = screens.compactMap { screen -> (NSScreen, CGRect)? in
                let part = screen.visibleFrame.intersection(rect)
                return part.isEmpty ? nil : (screen,part)
            }
            if let (screen, part) = matches.max(by: { $0.1.width * $0.1.height < $1.1.width * $1.1.height }) {
                return Placement(anchor:part,visible:screen.visibleFrame)
            }
        }
        let screen = screens.first { $0.frame.contains(mouse) } ?? primary
        return Placement(anchor:CGRect(origin:mouse,size:.zero),visible:screen.visibleFrame)
    }

    private static func selectionBounds(_ selection: Selection?) -> CGRect? {
        let element: AXUIElement
        var range = CFRange()
        if let selection {
            guard let span = selection.range else { return nil }
            range = span
            element = selection.element
        } else {
            // Services supplies the text on a private pasteboard. Ask only for
            // geometry, before activating our panel. Services can run without AX.
            guard AXIsProcessTrusted() else { return nil }
            let system = AXUIElementCreateSystemWide()
            AXUIElementSetMessagingTimeout(system, 0.15)
            var focused: CFTypeRef?
            guard AXUIElementCopyAttributeValue(system,kAXFocusedUIElementAttribute as CFString,&focused) == .success,
                  let focused, CFGetTypeID(focused) == AXUIElementGetTypeID() else { return nil }
            element = focused as! AXUIElement
            AXUIElementSetMessagingTimeout(element, 0.15)
            var raw: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element,kAXSelectedTextRangeAttribute as CFString,&raw) == .success,
                  let raw, CFGetTypeID(raw) == AXValueGetTypeID(),
                  AXValueGetValue(raw as! AXValue,.cfRange,&range) else { return nil }
        }
        guard range.location >= 0, range.length > 0,
              let span = AXValueCreate(.cfRange,&range) else { return nil }
        var result: CFTypeRef?
        var rect = CGRect.zero
        guard AXUIElementCopyParameterizedAttributeValue(element,kAXBoundsForRangeParameterizedAttribute as CFString,
                                                         span,&result) == .success,
              let result, CFGetTypeID(result) == AXValueGetTypeID(),
              AXValueGetValue(result as! AXValue,.cgRect,&rect),
              rect.width > 0, rect.height > 0, rect.minX.isFinite, rect.minY.isFinite,
              rect.maxX.isFinite, rect.maxY.isFinite else { return nil }
        return rect
    }

    static let petSize = CGSize(width:204,height:72)
    static let catCenter: CGFloat = 37

    // Align the cat itself, not the center of the longer status label.
    func petOrigin() -> CGPoint {
        origin(for:Self.petSize, gap:3, alignment:Self.catCenter)
    }

    func origin(for size: CGSize, gap: CGFloat = 10, alignment: CGFloat? = nil) -> CGPoint {
        let below = anchor.minY - gap - size.height
        let above = anchor.maxY + gap
        var x = anchor.midX - (alignment ?? size.width/2)
        var y = below
        if below < visible.minY {
            if above + size.height <= visible.maxY {
                y = above
            } else if anchor.maxX + gap + size.width <= visible.maxX {
                x = anchor.maxX + gap
                y = anchor.midY - size.height/2
            } else if anchor.minX - gap - size.width >= visible.minX {
                x = anchor.minX - gap - size.width
                y = anchor.midY - size.height/2
            } else if visible.maxY - anchor.maxY > anchor.minY - visible.minY {
                y = above
            }
        }
        return CGPoint(x:max(visible.minX,min(x.rounded(),visible.maxX-size.width)),
                       y:max(visible.minY,min(y.rounded(),visible.maxY-size.height)))
    }
}
