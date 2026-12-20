import AppKit
import SwiftUI
import TuckCore

/// A sample history for drawing the panel without a real one. Nothing here is anybody's data.
@MainActor
final class DemoHost: PanelHost {
    let settings = AppSettings(defaults: UserDefaults(suiteName: "io.target1m.tuck.demo") ?? .standard)
    private var history = History()
    private var payloads: [UUID: ClipPayload] = [:]
    private let index = SearchIndex()

    init() {
        let now = Date()
        func text(_ value: String, _ bundleID: String, _ name: String, minutesAgo: Double, pinned: Bool = false) {
            let payload = ClipPayload(items: [[Representation(type: PasteboardTypes.string, data: Data(value.utf8))]])
            add(payload, bundleID, name, now.addingTimeInterval(-minutesAgo * 60), pinned: pinned)
        }

        text("support@example.com", "com.apple.mail", "Mail", minutesAgo: 2 * 24 * 60, pinned: true)
        text("1 Infinite Loop, Cupertino, CA 95014", "com.apple.Maps", "Maps", minutesAgo: 3 * 24 * 60, pinned: true)
        if let png = Self.samplePicture() {
            add(ClipPayload(items: [[Representation(type: PasteboardTypes.png, data: png)]]),
                "com.apple.Preview", "Preview", now.addingTimeInterval(-3 * 3600), pinned: false)
        }
        let fileURL = URL(fileURLWithPath: "/Users/you/Desktop/Proposal 2027.pdf")
        add(ClipPayload(items: [[Representation(type: PasteboardTypes.fileURL, data: fileURL.dataRepresentation)]]),
            "com.apple.finder", "Finder", now.addingTimeInterval(-2 * 3600), pinned: false)
        text("Meeting notes: Thursday at 2 pm. Budget, the hiring plan and the launch date. Everyone brings their own numbers.",
             "com.apple.Notes", "Notes", minutesAgo: 95)
        text("https://developer.apple.com/documentation/appkit/nspasteboard", "com.apple.Safari", "Safari", minutesAgo: 40)
        text("""
            func sealed(_ data: Data, key: SymmetricKey) throws -> Data {
                let box = try AES.GCM.seal(data, using: key)
                guard let combined = box.combined else {
                    throw CryptoKitError.incorrectParameterSize
                }
                return combined
            }
            """, "com.apple.dt.Xcode", "Xcode", minutesAgo: 12)
        text("git push origin main", "com.apple.Terminal", "Terminal", minutesAgo: 3)
        text("See you at 7, usual place?", "com.apple.MobileSMS", "Messages", minutesAgo: 1)
    }

    private func add(_ payload: ClipPayload, _ bundleID: String, _ name: String, _ date: Date, pinned: Bool) {
        let item = ClipFactory.makeItem(payload: payload, sourceBundleID: bundleID, sourceAppName: name, now: date)
        history.insert(item, limit: 1000)
        payloads[item.id] = payload
        if pinned { history.setPinned(true, id: item.id, at: date) }
    }

    /// A small landscape: sky, sun, two hills and a lake.
    private static func samplePicture() -> Data? {
        let size = NSSize(width: 1600, height: 1000)
        let image = NSImage(size: size, flipped: false) { rect in
            NSGradient(colors: [NSColor(srgbRed: 0.98, green: 0.72, blue: 0.45, alpha: 1),
                                NSColor(srgbRed: 0.55, green: 0.62, blue: 0.95, alpha: 1)])?.draw(in: rect, angle: 90)
            NSColor(srgbRed: 1, green: 0.86, blue: 0.45, alpha: 1).setFill()
            NSBezierPath(ovalIn: NSRect(x: 1040, y: 560, width: 220, height: 220)).fill()
            NSColor(srgbRed: 0.24, green: 0.36, blue: 0.52, alpha: 1).setFill()
            let far = NSBezierPath()
            far.move(to: NSPoint(x: 0, y: 330)); far.line(to: NSPoint(x: 420, y: 640)); far.line(to: NSPoint(x: 800, y: 380))
            far.line(to: NSPoint(x: 1180, y: 560)); far.line(to: NSPoint(x: 1600, y: 300)); far.line(to: NSPoint(x: 1600, y: 0))
            far.line(to: NSPoint(x: 0, y: 0)); far.close(); far.fill()
            NSColor(srgbRed: 0.16, green: 0.42, blue: 0.40, alpha: 1).setFill()
            let near = NSBezierPath()
            near.move(to: NSPoint(x: 0, y: 220)); near.curve(to: NSPoint(x: 1600, y: 260), controlPoint1: NSPoint(x: 500, y: 420),
                                                             controlPoint2: NSPoint(x: 1100, y: 120))
            near.line(to: NSPoint(x: 1600, y: 0)); near.line(to: NSPoint(x: 0, y: 0)); near.close(); near.fill()
            NSColor(srgbRed: 0.55, green: 0.75, blue: 0.95, alpha: 0.85).setFill()
            NSBezierPath(ovalIn: NSRect(x: 380, y: 40, width: 860, height: 120)).fill()
            return true
        }
        guard let tiff = image.tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else { return nil }
        return rep.representation(using: .png, properties: [:])
    }

    var bundleIDs: [String] { history.items.compactMap(\.sourceBundleID) }

    var isPaused: Bool { false }
    var totalCount: Int { history.items.count }
    var notice: String? { nil }
    func items(matching query: String) -> [ClipItem] { Search.filter(history.items, query: query, index: index) }
    func use(_ item: ClipItem, mode: UseMode) {}
    func togglePin(_ id: UUID) {}
    func delete(_ id: UUID) {}
    func loadPayload(id: UUID, completion: @escaping @MainActor @Sendable (ClipPayload?) -> Void) { completion(payloads[id]) }
    func openSettings() {}
}

/// Draws the README's screenshots: the panel and the Settings window from sample data, each on a
/// gradient background, at 2720 × 1700 pixels.
@MainActor
enum Snapshot {
    private static let canvas = NSSize(width: 1360, height: 850)

    static func render(to folder: String) -> Int32 {
        let directory = URL(fileURLWithPath: folder, isDirectory: true)
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        warmUpIcons()
        // Run from `swift build` output there is no app bundle, so no icon: use the one in Resources.
        if Bundle.main.bundleIdentifier == nil, let icon = NSImage(contentsOfFile: "Resources/AppIcon.icns") {
            NSApp.applicationIconImage = icon
        }
        if Bundle.main.bundleIdentifier == nil {
            AboutPane.infoOverride = NSDictionary(contentsOfFile: "Resources/Info.plist") as? [String: Any]
        }

        let panels: [(file: String, appearance: NSAppearance.Name, query: String, row: Int, colors: (NSColor, NSColor))] = [
            ("panel.png", .darkAqua, "", 4, (rgb(0x0F766E), rgb(0x312E81))),
            ("pictures.png", .aqua, "", 8, (rgb(0x99F6E4), rgb(0xC7D2FE))),
            ("search.png", .darkAqua, "main push", 0, (rgb(0x134E4A), rgb(0x1E1B4B))),
        ]
        for entry in panels {
            let host = DemoHost()
            let controller = PanelController(host: host)
            guard let appearance = NSAppearance(named: entry.appearance) else { return 1 }
            controller.panel.appearance = appearance
            let view = controller.contentView
            view.frame = NSRect(origin: .zero, size: PanelController.size)
            controller.prepareForSnapshot(query: entry.query, selectedRow: entry.row)
            spinRunLoop()
            controller.prepareForSnapshot(query: entry.query, selectedRow: entry.row)
            guard let picture = image(of: view, appearance: appearance, cornerRadius: 14),
                  write(framed(picture, colors: entry.colors), to: directory.appendingPathComponent(entry.file)) else { return 1 }
        }

        let settings = AppSettings(defaults: UserDefaults(suiteName: "io.target1m.tuck.demo") ?? .standard)
        let app = AppController(settings: settings)
        let panes: [(file: String, index: Int, colors: (NSColor, NSColor))] = [
            ("settings-history.png", 1, (rgb(0x5EEAD4), rgb(0x818CF8))),
            ("settings-about.png", 3, (rgb(0x2DD4BF), rgb(0x6366F1))),
        ]
        for pane in panes {
            let window = SettingsWindowController.makeWindow(app: app)
            window.appearance = NSAppearance(named: .aqua)
            (window.contentViewController as? NSTabViewController)?.selectedTabViewItemIndex = pane.index
            window.setFrameOrigin(NSPoint(x: -20_000, y: -20_000))
            window.orderFrontRegardless()
            spinRunLoop()
            guard let frameView = window.contentView?.superview,
                  let picture = image(of: frameView, appearance: window.effectiveAppearance, cornerRadius: 12) else { return 1 }
            window.orderOut(nil)
            guard write(framed(picture, colors: pane.colors), to: directory.appendingPathComponent(pane.file)) else { return 1 }
        }
        return 0
    }

    private static func rgb(_ hex: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }

    /// App icons load lazily; ask for each one early so they are there when the rows draw.
    private static func warmUpIcons() {
        for bundleID in DemoHost().bundleIDs {
            if let icon = AppIcons.icon(forBundleID: bundleID) {
                _ = icon.cgImage(forProposedRect: nil, context: nil, hints: nil)
            }
        }
        spinRunLoop(seconds: 1)
    }

    private static func spinRunLoop(seconds: TimeInterval = 0.3) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    /// The view drawn at 2× on its window's background colour, with rounded corners.
    private static func image(of view: NSView, appearance: NSAppearance, cornerRadius: CGFloat) -> NSImage? {
        view.layoutSubtreeIfNeeded()
        let bounds = view.bounds
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(bounds.width * 2), pixelsHigh: Int(bounds.height * 2),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        rep.size = bounds.size
        view.cacheDisplay(in: bounds, to: rep)

        let result = NSImage(size: bounds.size)
        result.lockFocus()
        appearance.performAsCurrentDrawingAppearance {
            let shape = NSBezierPath(roundedRect: bounds, xRadius: cornerRadius, yRadius: cornerRadius)
            shape.addClip()
            // Vibrancy cannot be captured offscreen: paint the plain window colour under it.
            NSColor.windowBackgroundColor.setFill()
            bounds.fill()
            rep.draw(in: bounds)
            NSColor.separatorColor.setStroke()
            shape.lineWidth = 1
            shape.stroke()
        }
        result.unlockFocus()
        return result
    }

    /// Centres the picture on a diagonal gradient, with a soft shadow.
    private static func framed(_ picture: NSImage, colors: (NSColor, NSColor)) -> NSBitmapImageRep {
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(canvas.width * 2), pixelsHigh: Int(canvas.height * 2),
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = canvas
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let bounds = NSRect(origin: .zero, size: canvas)
        NSGradient(starting: colors.0, ending: colors.1)?.draw(in: bounds, angle: -35)

        let size = picture.size
        let origin = NSPoint(x: (canvas.width - size.width) / 2, y: (canvas.height - size.height) / 2)
        let shadow = NSShadow()
        shadow.shadowColor = NSColor.black.withAlphaComponent(0.45)
        shadow.shadowBlurRadius = 40
        shadow.shadowOffset = NSSize(width: 0, height: -14)
        shadow.set()
        picture.draw(in: NSRect(origin: origin, size: size))
        NSGraphicsContext.restoreGraphicsState()
        return rep
    }

    private static func write(_ rep: NSBitmapImageRep, to url: URL) -> Bool {
        guard let png = rep.representation(using: .png, properties: [:]) else { return false }
        do {
            try png.write(to: url)
            print(url.path)
            return true
        } catch {
            print("Could not write \(url.path): \(error)")
            return false
        }
    }
}
