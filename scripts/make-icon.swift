// Draws Tuck's app icon and writes Resources/AppIcon.icns (plus docs/icon.png).
//
// The mark is a stitched pocket in teals with dark outlines, with three cards tucked into it:
// a note, a picture and a page of text, the things a clipboard keeps. Core Graphics only: no image
// files, no SF Symbols (their licence does not allow them in app icons), no third-party tools.
//
//   swift scripts/make-icon.swift Resources/AppIcon.icns docs/icon.png
import AppKit

let arguments = CommandLine.arguments
let icnsURL = URL(fileURLWithPath: arguments.count > 1 ? arguments[1] : "AppIcon.icns")
let previewURL = arguments.count > 2 ? URL(fileURLWithPath: arguments[2]) : nil

func color(_ hex: UInt32, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(
        srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
        blue: CGFloat(hex & 0xFF) / 255, alpha: alpha
    )
}

func gradient(_ stops: [(UInt32, CGFloat, CGFloat)]) -> CGGradient {
    CGGradient(
        colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
        colors: stops.map { color($0.0, $0.1) } as CFArray,
        locations: stops.map(\.2)
    )!
}

// Palette.
let outline: UInt32 = 0x081012
let backgroundTop: UInt32 = 0x10242B
let backgroundBottom: UInt32 = 0x070B0E
let glow: UInt32 = 0x2DD4BF
let pocketTop: UInt32 = 0x34D9C3
let pocketBottom: UInt32 = 0x0E7C72
let stitch: UInt32 = 0xD5FFF7
let noteFill: UInt32 = 0xFFE9A8
let noteLine: UInt32 = 0xC48A1C
let photoTop: UInt32 = 0xBFE3FF
let photoBottom: UInt32 = 0x8EC5FF
let pageFill: UInt32 = 0xF7FAFC
let pageLine: UInt32 = 0x8696A7

/// A card, drawn centred on the origin: `size` wide and tall, rounded, filled, outlined.
func card(_ ctx: CGContext, size: CGSize, fill: CGGradient, contents: (CGContext, CGRect) -> Void) {
    let rect = CGRect(x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height)
    let path = CGPath(roundedRect: rect, cornerWidth: 34, cornerHeight: 34, transform: nil)
    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()
    ctx.drawLinearGradient(fill, start: CGPoint(x: 0, y: rect.minY), end: CGPoint(x: 0, y: rect.maxY), options: [])
    contents(ctx, rect)
    ctx.restoreGState()
    ctx.addPath(path)
    ctx.setStrokeColor(color(outline))
    ctx.setLineWidth(20)
    ctx.strokePath()
}

func textLines(_ ctx: CGContext, in rect: CGRect, color lineColor: CGColor, widths: [CGFloat]) {
    ctx.setStrokeColor(lineColor)
    ctx.setLineWidth(20)
    ctx.setLineCap(.round)
    for (index, fraction) in widths.enumerated() {
        let y = rect.minY + 70 + CGFloat(index) * 52
        ctx.move(to: CGPoint(x: rect.minX + 58, y: y))
        ctx.addLine(to: CGPoint(x: rect.minX + 58 + (rect.width - 116) * fraction, y: y))
    }
    ctx.strokePath()
}

/// Draws the icon at 1024 × 1024 points, top-left origin.
func drawIcon(_ ctx: CGContext) {
    let side: CGFloat = 1024

    // Background: deep teal-black with a soft glow behind the pocket.
    ctx.drawLinearGradient(
        gradient([(backgroundTop, 1, 0), (backgroundBottom, 1, 1)]),
        start: CGPoint(x: 0, y: 0), end: CGPoint(x: side, y: side), options: [])
    ctx.drawRadialGradient(
        gradient([(glow, 0.42, 0), (glow, 0.14, 0.55), (glow, 0, 1)]),
        startCenter: CGPoint(x: 512, y: 520), startRadius: 0,
        endCenter: CGPoint(x: 512, y: 520), endRadius: 470, options: [])

    let cardSize = CGSize(width: 330, height: 400)

    // Left: a sticky note, tilted back.
    ctx.saveGState()
    ctx.translateBy(x: 390, y: 430)
    ctx.rotate(by: -0.26)
    card(ctx, size: cardSize, fill: gradient([(noteFill, 1, 0), (0xFFD877, 1, 1)])) { ctx, rect in
        textLines(ctx, in: rect, color: color(noteLine, 0.9), widths: [0.72, 0.5, 0.62])
    }
    ctx.restoreGState()

    // Right: a picture, tilted forward.
    ctx.saveGState()
    ctx.translateBy(x: 640, y: 420)
    ctx.rotate(by: 0.22)
    card(ctx, size: cardSize, fill: gradient([(photoTop, 1, 0), (photoBottom, 1, 1)])) { ctx, rect in
        // Sun and two hills.
        ctx.setFillColor(color(0xFFC94D))
        ctx.fillEllipse(in: CGRect(x: rect.maxX - 140, y: rect.minY + 52, width: 78, height: 78))
        ctx.setFillColor(color(0x2F8F6B))
        ctx.move(to: CGPoint(x: rect.minX - 10, y: rect.minY + 250))
        ctx.addLine(to: CGPoint(x: rect.minX + 110, y: rect.minY + 130))
        ctx.addLine(to: CGPoint(x: rect.minX + 250, y: rect.minY + 270))
        ctx.addLine(to: CGPoint(x: rect.minX - 10, y: rect.maxY))
        ctx.closePath()
        ctx.fillPath()
        ctx.setFillColor(color(0x1F6F55))
        ctx.move(to: CGPoint(x: rect.minX + 90, y: rect.maxY))
        ctx.addLine(to: CGPoint(x: rect.minX + 230, y: rect.minY + 170))
        ctx.addLine(to: CGPoint(x: rect.maxX + 10, y: rect.minY + 300))
        ctx.addLine(to: CGPoint(x: rect.maxX + 10, y: rect.maxY))
        ctx.closePath()
        ctx.fillPath()
    }
    ctx.restoreGState()

    // Middle: a page of text, standing straight and tallest.
    ctx.saveGState()
    ctx.translateBy(x: 512, y: 395)
    card(ctx, size: CGSize(width: 330, height: 420), fill: gradient([(pageFill, 1, 0), (0xDCE4EC, 1, 1)])) { ctx, rect in
        textLines(ctx, in: rect, color: color(pageLine), widths: [0.78, 0.6, 0.7, 0.45])
    }
    ctx.restoreGState()

    // The pocket in front, casting a soft shadow up onto the cards.
    let left: CGFloat = 214, right: CGFloat = 810, top: CGFloat = 486, bottom: CGFloat = 858
    let pocket = CGMutablePath()
    pocket.move(to: CGPoint(x: left, y: top))
    pocket.addQuadCurve(to: CGPoint(x: right, y: top), control: CGPoint(x: 512, y: top + 70))
    pocket.addLine(to: CGPoint(x: right, y: bottom - 130))
    pocket.addQuadCurve(to: CGPoint(x: right - 130, y: bottom), control: CGPoint(x: right, y: bottom))
    pocket.addLine(to: CGPoint(x: left + 130, y: bottom))
    pocket.addQuadCurve(to: CGPoint(x: left, y: bottom - 130), control: CGPoint(x: left, y: bottom))
    pocket.closeSubpath()

    ctx.saveGState()
    ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 36, color: color(0x000000, 0.45))
    ctx.addPath(pocket)
    ctx.setFillColor(color(pocketBottom))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.saveGState()
    ctx.addPath(pocket)
    ctx.clip()
    ctx.drawLinearGradient(
        gradient([(pocketTop, 1, 0), (pocketBottom, 1, 1)]),
        start: CGPoint(x: 0, y: top), end: CGPoint(x: 0, y: bottom), options: [])
    // A lighter band along the opening, like a hem.
    let hem = CGMutablePath()
    hem.move(to: CGPoint(x: left, y: top))
    hem.addQuadCurve(to: CGPoint(x: right, y: top), control: CGPoint(x: 512, y: top + 70))
    hem.addLine(to: CGPoint(x: right, y: top + 56))
    hem.addQuadCurve(to: CGPoint(x: left, y: top + 56), control: CGPoint(x: 512, y: top + 126))
    hem.closeSubpath()
    ctx.addPath(hem)
    ctx.setFillColor(color(0xFFFFFF, 0.16))
    ctx.fillPath()
    ctx.restoreGState()

    ctx.addPath(pocket)
    ctx.setStrokeColor(color(outline))
    ctx.setLineWidth(22)
    ctx.setLineJoin(.round)
    ctx.strokePath()

    // Stitching: under the hem, and around the sides and the bottom.
    ctx.saveGState()
    ctx.setStrokeColor(color(stitch, 0.85))
    ctx.setLineWidth(10)
    ctx.setLineCap(.round)
    ctx.setLineDash(phase: 0, lengths: [26, 22])
    let inset: CGFloat = 46
    ctx.move(to: CGPoint(x: left + inset, y: top + 82))
    ctx.addQuadCurve(to: CGPoint(x: right - inset, y: top + 82), control: CGPoint(x: 512, y: top + 150))
    ctx.strokePath()
    let seam = CGMutablePath()
    seam.move(to: CGPoint(x: left + inset, y: top + 120))
    seam.addLine(to: CGPoint(x: left + inset, y: bottom - 120))
    seam.addQuadCurve(to: CGPoint(x: left + 130, y: bottom - inset), control: CGPoint(x: left + inset, y: bottom - inset))
    seam.addLine(to: CGPoint(x: right - 130, y: bottom - inset))
    seam.addQuadCurve(to: CGPoint(x: right - inset, y: bottom - 120), control: CGPoint(x: right - inset, y: bottom - inset))
    seam.addLine(to: CGPoint(x: right - inset, y: top + 120))
    ctx.addPath(seam)
    ctx.strokePath()
    ctx.restoreGState()
}

func render(pixels: Int) -> NSBitmapImageRep {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4,
        hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let context = NSGraphicsContext(bitmapImageRep: rep)!
    let ctx = context.cgContext
    let scale = CGFloat(pixels) / 1024
    ctx.translateBy(x: 0, y: CGFloat(pixels))
    ctx.scaleBy(x: scale, y: -scale)
    ctx.interpolationQuality = .high
    drawIcon(ctx)
    context.flushGraphics()
    return rep
}

let sizes: [(name: String, pixels: Int)] = [
    ("icon_16x16", 16), ("icon_16x16@2x", 32), ("icon_32x32", 32), ("icon_32x32@2x", 64),
    ("icon_128x128", 128), ("icon_128x128@2x", 256), ("icon_256x256", 256), ("icon_256x256@2x", 512),
    ("icon_512x512", 512), ("icon_512x512@2x", 1024),
]

let iconset = FileManager.default.temporaryDirectory.appendingPathComponent("Tuck-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: iconset) }
for size in sizes {
    let png = render(pixels: size.pixels).representation(using: .png, properties: [:])!
    try png.write(to: iconset.appendingPathComponent(size.name + ".png"))
}

let iconutil = Process()
iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
iconutil.arguments = ["-c", "icns", iconset.path, "-o", icnsURL.path]
try iconutil.run()
iconutil.waitUntilExit()
guard iconutil.terminationStatus == 0 else { exit(1) }
print("Wrote \(icnsURL.path)")

if let previewURL {
    try FileManager.default.createDirectory(at: previewURL.deletingLastPathComponent(), withIntermediateDirectories: true)
    try render(pixels: 1024).representation(using: .png, properties: [:])!.write(to: previewURL)
    print("Wrote \(previewURL.path)")
}
