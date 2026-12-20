import AppKit
import Testing
@testable import TuckCore

/// An uncompressed TIFF the way Preview or Safari put a picture on the pasteboard.
func makeTIFF(width: Int, height: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    NSGradient(colors: [.systemBlue, .systemPurple])?.draw(in: NSRect(x: 0, y: 0, width: width, height: height), angle: 30)
    NSGraphicsContext.restoreGraphicsState()
    return rep.tiffRepresentation!
}

@Suite("Pictures")
struct ImageTests {
    @Test("A Retina-sized TIFF over the limit is kept, as a much smaller PNG")
    func bigTIFFIsKept() throws {
        let tiff = makeTIFF(width: 3024, height: 1964)
        #expect(tiff.count > 20 * 1024 * 1024)
        let raw = ClipPayload(items: [[Representation(type: PasteboardTypes.tiff, data: tiff)]])
        let rules = CaptureRules(maxItemBytes: 10 * 1024 * 1024)

        // Before the fix this copy was dropped without a word.
        #expect(CaptureFilter.fit(raw, rules: rules) == .failure(.tooLarge(tiff.count)))

        let kept = try CaptureFilter.finish(raw, rules: rules).get()
        #expect(kept.allTypes == [PasteboardTypes.png])
        #expect(kept.byteCount < rules.maxItemBytes)

        let item = ClipFactory.makeItem(payload: kept, sourceBundleID: "com.apple.Preview", sourceAppName: "Preview")
        #expect(item.kind == .image)
        #expect(item.title == "Image 3024×1964")
        #expect(item.thumbnail != nil)
    }

    @Test("The PNG holds the same picture, pixel for pixel")
    func pngIsLossless() throws {
        let tiff = makeTIFF(width: 64, height: 48)
        let png = try #require(ImageCompactor.pngData(from: tiff))
        let before = try #require(NSBitmapImageRep(data: tiff))
        let after = try #require(NSBitmapImageRep(data: png))
        #expect(after.pixelsWide == 64 && after.pixelsHigh == 48)
        for (x, y) in [(0, 0), (10, 20), (63, 47), (32, 24)] {
            #expect(before.colorAt(x: x, y: y) == after.colorAt(x: x, y: y))
        }
    }

    @Test("An item that already has a PNG is left alone")
    func existingPNGUntouched() {
        let png = Representation(type: PasteboardTypes.png, data: Data([1, 2, 3]))
        let tiff = Representation(type: PasteboardTypes.tiff, data: Data([4, 5, 6]))
        #expect(ImageCompactor.compactItem([png, tiff]) == [png, tiff])
    }

    @Test("Data that is not a picture is left alone")
    func notAnImage() {
        let bogus = Representation(type: PasteboardTypes.tiff, data: Data("not a tiff".utf8))
        #expect(ImageCompactor.compactItem([bogus]) == [bogus])
    }

    @Test("A picture copied with its web address is a picture, found by the address")
    func imageWithURL() throws {
        let png = try #require(ImageCompactor.pngData(from: makeTIFF(width: 200, height: 100)))
        let payload = ClipPayload(items: [[
            Representation(type: PasteboardTypes.png, data: png),
            Representation(type: PasteboardTypes.url, data: Data("https://example.com/kedi.png".utf8)),
            Representation(type: PasteboardTypes.html, data: Data("<img src=\"https://example.com/kedi.png\">".utf8)),
        ]])
        let item = ClipFactory.makeItem(payload: payload, sourceBundleID: "com.apple.Safari", sourceAppName: "Safari")
        #expect(item.kind == .image)
        #expect(item.title == "Image 200×100")
        #expect(Search.filter([item], query: "kedi", index: SearchIndex()).count == 1)
    }

    @Test("A picture with real text next to it (a table cell, say) is text")
    func imageWithText() throws {
        let png = try #require(ImageCompactor.pngData(from: makeTIFF(width: 20, height: 20)))
        let payload = ClipPayload(items: [[
            Representation(type: PasteboardTypes.string, data: Data("Toplam: 42".utf8)),
            Representation(type: PasteboardTypes.png, data: png),
        ]])
        #expect(ClipFactory.kind(of: payload) == .text)
    }
}
