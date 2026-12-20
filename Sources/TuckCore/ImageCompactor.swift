import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Many apps (Preview, Safari, Photos) put pictures on the pasteboard as uncompressed TIFF:
/// a Retina-sized picture comes to over 20 MB, a 5K one to over 50 MB. The same picture as PNG
/// is lossless and usually a small fraction of that, so Tuck stores PNG instead.
public enum ImageCompactor {
    /// Replaces each item's TIFF with a PNG of the same picture, unless the item already has a PNG
    /// or the PNG would not be smaller.
    public static func compact(_ payload: ClipPayload) -> ClipPayload {
        ClipPayload(items: payload.items.map(compactItem))
    }

    static func compactItem(_ item: [Representation]) -> [Representation] {
        guard !item.contains(where: { $0.type == PasteboardTypes.png }),
              let index = item.firstIndex(where: { $0.type == PasteboardTypes.tiff }),
              let png = pngData(from: item[index].data),
              png.count < item[index].data.count else { return item }
        var compacted = item
        compacted[index] = Representation(type: PasteboardTypes.png, data: png)
        return compacted
    }

    /// The first image in `data`, re-encoded as PNG with its colour profile and orientation kept.
    static func pngData(from data: Data) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil), CGImageSourceGetCount(source) > 0 else { return nil }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output as CFMutableData, UTType.png.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImageFromSource(destination, source, 0, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }
}

extension CaptureFilter {
    /// Everything that happens to a copy between reading it and storing it: pictures are compacted,
    /// then the size limit applies. Slow for big pictures, so the app runs it off the main thread.
    public static func finish(_ payload: ClipPayload, rules: CaptureRules) -> Result<ClipPayload, SkipReason> {
        fit(ImageCompactor.compact(payload), rules: rules)
    }
}
