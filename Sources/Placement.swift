import AppKit
import ApplicationServices

// AX uses a top-left origin on the primary display. AppKit uses bottom-left.
struct Placement {
    let anchor: CGRect
    let visible: CGRect
    let composer: CGRect?

    static func appKitRect(_ rect: CGRect, primaryTop: CGFloat) -> CGRect {
        CGRect(x:rect.minX, y:primaryTop - rect.maxY, width:rect.width, height:rect.height)
    }

    init(anchor: CGRect, visible: CGRect, composer: CGRect? = nil) {
        self.composer = composer
        self.anchor = anchor
        self.visible = visible.insetBy(dx:8, dy:8)
    }

    static func near(_ selection: Selection?, mouse: NSPoint = NSEvent.mouseLocation) -> Placement? {
        let screens = NSScreen.screens
        guard let primary = screens.first else { return nil }
        let (bounds,field) = geometry(selection)
        let text = bounds.map { appKitRect($0, primaryTop:primary.frame.maxY) }
        let composer = field.map { appKitRect($0, primaryTop:primary.frame.maxY) }
        if let rect = text ?? composer {
            let matches = screens.compactMap { screen -> (NSScreen, CGRect)? in
                let part = screen.visibleFrame.intersection(rect)
                return part.isEmpty ? nil : (screen,part)
            }
            if let (screen, part) = matches.max(by: { $0.1.width * $0.1.height < $1.1.width * $1.1.height }) {
                let field = composer?.intersection(screen.visibleFrame)
                let anchor = text != nil ? part : CGRect(origin:part.contains(mouse) ? mouse : CGPoint(x:part.midX,y:part.midY),size:.zero)
                return Placement(anchor:anchor, visible:screen.visibleFrame, composer:field)
            }
        }
        let screen = screens.first { $0.frame.contains(mouse) } ?? primary
        return Placement(anchor:CGRect(origin:mouse,size:.zero),visible:screen.visibleFrame)
    }

    private static func geometry(_ selection: Selection?) -> (CGRect?,CGRect?) {
        let element: AXUIElement
        var range = CFRange()
        if let selection {
            range = selection.range ?? CFRange()
            element = selection.element
        } else {
            // Services supplies the text on a private pasteboard. Ask only for
            // geometry, before activating our panel. Services can run without AX.
            guard AXIsProcessTrusted() else { return (nil,nil) }
            let system = AXUIElementCreateSystemWide()
            AXUIElementSetMessagingTimeout(system, 0.15)
            var focused: CFTypeRef?
            guard AXUIElementCopyAttributeValue(system,kAXFocusedUIElementAttribute as CFString,&focused) == .success,
                  let focused, CFGetTypeID(focused) == AXUIElementGetTypeID() else { return (nil,nil) }
            element = focused as! AXUIElement
            AXUIElementSetMessagingTimeout(element, 0.15)
            var raw: CFTypeRef?
            guard AXUIElementCopyAttributeValue(element,kAXSelectedTextRangeAttribute as CFString,&raw) == .success,
                  let raw, CFGetTypeID(raw) == AXValueGetTypeID(),
                  AXValueGetValue(raw as! AXValue,.cfRange,&range) else { return (nil,fieldBounds(element)) }
        }
        let field = fieldBounds(element)
        guard range.location >= 0, range.length > 0,
              let span = AXValueCreate(.cfRange,&range) else { return (nil,field) }
        var result: CFTypeRef?
        var rect = CGRect.zero
        guard AXUIElementCopyParameterizedAttributeValue(element,kAXBoundsForRangeParameterizedAttribute as CFString,
                                                         span,&result) == .success,
              let result, CFGetTypeID(result) == AXValueGetTypeID(),
              AXValueGetValue(result as! AXValue,.cgRect,&rect),
              rect.width > 0, rect.height > 0, rect.minX.isFinite, rect.minY.isFinite,
              rect.maxX.isFinite, rect.maxY.isFinite else { return (nil,field) }
        return (rect,field)
    }

    private static func fieldBounds(_ element: AXUIElement) -> CGRect? {
        var location: CFTypeRef?, dimensions: CFTypeRef?
        var point = CGPoint.zero, size = CGSize.zero
        guard AXUIElementCopyAttributeValue(element,kAXPositionAttribute as CFString,&location) == .success,
              AXUIElementCopyAttributeValue(element,kAXSizeAttribute as CFString,&dimensions) == .success,
              let location, let dimensions, CFGetTypeID(location) == AXValueGetTypeID(),
              CFGetTypeID(dimensions) == AXValueGetTypeID(),
              AXValueGetValue(location as! AXValue,.cgPoint,&point),
              AXValueGetValue(dimensions as! AXValue,.cgSize,&size),
              size.width > 0, size.height > 0, point.x.isFinite, point.y.isFinite,
              size.width.isFinite, size.height.isFinite else { return nil }
        return CGRect(origin:point,size:size)
    }

    static let petSize = CGSize(width:204,height:72)
    static let catCenter: CGFloat = 37

    // Align the cat itself, not the center of the longer status label.
    func petOrigin() -> CGPoint {
        let size = Self.petSize
        let x = max(visible.minX, min((anchor.midX-Self.catCenter).rounded(),visible.maxX-size.width))
        // A mouse point or a single line can be only part of a wrapped selection.
        // Prefer the outside of the entire editable field when it fits on screen.
        let gap: CGFloat = 7
        func outside(_ area: CGRect) -> CGPoint? {
            let y = max(visible.minY,min((anchor.midY-size.height/2).rounded(),visible.maxY-size.height))
            let choices = [CGPoint(x:x,y:floor(area.minY-gap-size.height)),
                           CGPoint(x:x,y:ceil(area.maxY+gap)),
                           CGPoint(x:ceil(area.maxX+gap),y:y),
                           CGPoint(x:floor(area.minX-gap-size.width),y:y)]
            return choices.first { visible.contains(CGRect(origin:$0,size:size)) }
        }
        if let field = composer, !field.isEmpty, field.height >= 46,
           let point = outside(field.union(anchor)) { return point }
        if !anchor.isEmpty {
            let reserve: CGFloat = anchor.height < 40 ? 56 : 0
            if let point = outside(anchor.insetBy(dx:0,dy:-reserve)) { return point }
        }
        // No reliable geometry. Park on the far vertical edge rather than
        // treating a point as the whole draft.
        return CGPoint(x:x,y:anchor.midY < visible.midY ? visible.maxY-size.height : visible.minY)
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
