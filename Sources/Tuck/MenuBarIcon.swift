import AppKit

/// The menu bar icon: Tuck's app icon in one colour. A note with a folded corner is tucked into a
/// pocket, with a second card tilted behind it at half strength. Drawn in code (no image files,
/// no SF Symbols) so it stays sharp at every scale.
enum MenuBarIcon {
    static let image: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            guard let context = NSGraphicsContext.current else { return false }
            // The cut-outs below erase what is under them, so draw into a layer of our own.
            context.cgContext.beginTransparencyLayer(auxiliaryInfo: nil)
            defer { context.cgContext.endTransparencyLayer() }

            NSColor(white: 0, alpha: 0.5).setFill()
            rotated(rounded(2.4, 5.5, 6.5, 10.5, 1.3), by: 13, around: NSPoint(x: 5.6, y: 5.5)).fill()

            let note = note(x: 6.5, y: 5, width: 8.5, height: 12.5, fold: 3)
            erase(note, lineWidth: 2)
            NSColor.black.setFill()
            note.fill()
            erase(rounded(8.2, 14.1, 3.6, 1.1, 0.55))
            erase(rounded(8.2, 12, 5, 1.1, 0.55))

            let pocket = pocket(x: 1.5, y: 0.75, width: 15, height: 8.75, top: 1.25, bottom: 4)
            erase(pocket, lineWidth: 2.4)
            NSColor.black.setFill()
            pocket.fill()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Tuck"
        return image
    }()

    private static func rounded(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat, _ radius: CGFloat) -> NSBezierPath {
        NSBezierPath(roundedRect: NSRect(x: x, y: y, width: width, height: height), xRadius: radius, yRadius: radius)
    }

    /// A sheet with its top-right corner folded over.
    private static func note(x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat, fold: CGFloat) -> NSBezierPath {
        let r: CGFloat = 1.4
        let path = NSBezierPath()
        path.move(to: NSPoint(x: x + r, y: y))
        path.line(to: NSPoint(x: x + width - r, y: y))
        path.appendArc(withCenter: NSPoint(x: x + width - r, y: y + r), radius: r, startAngle: -90, endAngle: 0)
        path.line(to: NSPoint(x: x + width, y: y + height - fold))
        path.line(to: NSPoint(x: x + width - fold, y: y + height))
        path.line(to: NSPoint(x: x + r, y: y + height))
        path.appendArc(withCenter: NSPoint(x: x + r, y: y + height - r), radius: r, startAngle: 90, endAngle: 180)
        path.line(to: NSPoint(x: x, y: y + r))
        path.appendArc(withCenter: NSPoint(x: x + r, y: y + r), radius: r, startAngle: 180, endAngle: 270)
        path.close()
        return path
    }

    /// Square-ish top corners and a deep, rounded bottom.
    private static func pocket(x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat, top: CGFloat, bottom: CGFloat) -> NSBezierPath {
        let path = NSBezierPath()
        path.move(to: NSPoint(x: x + top, y: y + height))
        path.line(to: NSPoint(x: x + width - top, y: y + height))
        path.appendArc(withCenter: NSPoint(x: x + width - top, y: y + height - top), radius: top, startAngle: 90, endAngle: 0, clockwise: true)
        path.line(to: NSPoint(x: x + width, y: y + bottom))
        path.appendArc(withCenter: NSPoint(x: x + width - bottom, y: y + bottom), radius: bottom, startAngle: 0, endAngle: -90, clockwise: true)
        path.line(to: NSPoint(x: x + bottom, y: y))
        path.appendArc(withCenter: NSPoint(x: x + bottom, y: y + bottom), radius: bottom, startAngle: 270, endAngle: 180, clockwise: true)
        path.line(to: NSPoint(x: x, y: y + height - top))
        path.appendArc(withCenter: NSPoint(x: x + top, y: y + height - top), radius: top, startAngle: 180, endAngle: 90, clockwise: true)
        path.close()
        return path
    }

    private static func rotated(_ path: NSBezierPath, by degrees: CGFloat, around center: NSPoint) -> NSBezierPath {
        var transform = AffineTransform(translationByX: -center.x, byY: -center.y)
        transform.append(AffineTransform(rotationByDegrees: degrees))
        transform.append(AffineTransform(translationByX: center.x, byY: center.y))
        let copy = path.copy() as! NSBezierPath
        copy.transform(using: transform)
        return copy
    }

    /// Clears the path's area (or, with a line width, a band around its edge) to leave a gap.
    private static func erase(_ path: NSBezierPath, lineWidth: CGFloat? = nil) {
        guard let context = NSGraphicsContext.current else { return }
        context.saveGraphicsState()
        context.compositingOperation = .destinationOut
        NSColor.black.set()
        if let lineWidth {
            path.lineWidth = lineWidth
            path.stroke()
        } else {
            path.fill()
        }
        context.restoreGraphicsState()
    }
}
