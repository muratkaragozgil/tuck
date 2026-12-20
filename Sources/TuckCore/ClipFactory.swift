import AppKit
import CryptoKit
import ImageIO
import UniformTypeIdentifiers

/// Turns a captured payload into the history entry that describes it.
public enum ClipFactory {
    public static let maxSearchCharacters = 200_000
    public static let maxTitleCharacters = 300
    public static let thumbnailPixels = 160

    public static func makeItem(
        payload: ClipPayload,
        sourceBundleID: String?,
        sourceAppName: String?,
        now: Date = Date(),
        id: UUID = UUID()
    ) -> ClipItem {
        let text = plainText(of: payload)
        let kind = kind(of: payload, text: text)

        var title = ""
        var searchText = ""
        var thumbnail: Data?
        var width: Int?
        var height: Int?

        switch kind {
        case .file:
            let urls = fileURLs(in: payload)
            title = urls.map(\.lastPathComponent).joined(separator: ", ")
            searchText = urls.map(\.path).joined(separator: "\n")
        case .image:
            if let data = imageData(in: payload) {
                let info = imageInfo(data)
                thumbnail = info.thumbnail
                width = info.width
                height = info.height
            }
            if let width, let height {
                title = "Image \(width)×\(height)"
            } else {
                title = "Image"
            }
            searchText = text ?? ""
        case .text, .richText:
            searchText = text ?? ""
            title = oneLine(searchText)
            if title.isEmpty {
                title = searchText.isEmpty ? "(empty)" : "(whitespace only)"
            }
        }

        if searchText.count > maxSearchCharacters {
            searchText = String(searchText.prefix(maxSearchCharacters))
        }

        return ClipItem(
            id: id,
            firstCopiedAt: now,
            lastCopiedAt: now,
            kind: kind,
            title: title,
            searchText: searchText,
            thumbnail: thumbnail,
            imageWidth: width,
            imageHeight: height,
            sourceBundleID: sourceBundleID,
            sourceAppName: sourceAppName,
            byteCount: payload.byteCount,
            contentHash: dedupKey(kind: kind, payload: payload, text: text ?? "")
        )
    }

    // MARK: - Kind

    public static func kind(of payload: ClipPayload) -> ClipKind {
        kind(of: payload, text: plainText(of: payload))
    }

    static func kind(of payload: ClipPayload, text: String?) -> ClipKind {
        let types = payload.allTypes
        if types.contains(PasteboardTypes.fileURL) {
            return .file
        }
        let hasImage = !types.isDisjoint(with: PasteboardTypes.images)
        // A browser's "Copy Image" also puts the picture's address or an <img> tag next to it:
        // that is still a picture. Only real plain text (a table cell, a paragraph with a photo)
        // makes a copy with a picture count as text.
        let plainString = payload.allData(ofType: PasteboardTypes.string)
            .compactMap { String(data: $0, encoding: .utf8) }
            .joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if hasImage, plainString.isEmpty {
            return .image
        }
        let hasText = !(text ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if hasText {
            return types.isDisjoint(with: PasteboardTypes.richText) ? .text : .richText
        }
        return hasImage ? .image : .text
    }

    // MARK: - Text

    /// The copy as plain text, without loading any web content: HTML is stripped by hand, never parsed by WebKit.
    public static func plainText(of payload: ClipPayload) -> String? {
        let strings = payload.allData(ofType: PasteboardTypes.string).compactMap { String(data: $0, encoding: .utf8) }
        if !strings.isEmpty {
            return strings.joined(separator: "\n")
        }
        if let data = payload.firstData(ofType: PasteboardTypes.url), let url = String(data: data, encoding: .utf8) {
            return url
        }
        if let data = payload.firstData(ofType: PasteboardTypes.rtf),
           let text = try? NSAttributedString(data: data, options: [.documentType: NSAttributedString.DocumentType.rtf], documentAttributes: nil) {
            return text.string
        }
        if let data = payload.firstData(ofType: PasteboardTypes.rtfd),
           let text = try? NSAttributedString(data: data, options: [.documentType: NSAttributedString.DocumentType.rtfd], documentAttributes: nil) {
            return text.string
        }
        if let data = payload.firstData(ofType: PasteboardTypes.html), let html = String(data: data, encoding: .utf8) {
            return stripHTML(html)
        }
        return nil
    }

    static func stripHTML(_ html: String) -> String {
        var text = html.replacingOccurrences(
            of: "<(script|style)[^>]*>[\\s\\S]*?</\\1>", with: " ", options: [.regularExpression, .caseInsensitive])
        text = text.replacingOccurrences(
            of: "<br\\s*/?>|</p>|</div>|</li>|</tr>|</h[1-6]>", with: "\n", options: [.regularExpression, .caseInsensitive])
        text = text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
        let entities = [("&nbsp;", " "), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&apos;", "'"), ("&amp;", "&")]
        for (entity, character) in entities {
            text = text.replacingOccurrences(of: entity, with: character)
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Collapses every run of whitespace, line breaks included, into one space.
    static func oneLine(_ text: String) -> String {
        let head = text.prefix(maxTitleCharacters * 8)
        let collapsed = head.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        return String(collapsed.prefix(maxTitleCharacters))
    }

    // MARK: - Files and images

    public static func fileURLs(in payload: ClipPayload) -> [URL] {
        payload.allData(ofType: PasteboardTypes.fileURL).compactMap { URL(dataRepresentation: $0, relativeTo: nil) }
    }

    public static func imageData(in payload: ClipPayload) -> Data? {
        for type in PasteboardTypes.imagePreference {
            if let data = payload.firstData(ofType: type) { return data }
        }
        return nil
    }

    public static func imageInfo(_ data: Data) -> (thumbnail: Data?, width: Int?, height: Int?) {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return (nil, nil, nil) }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let width = properties?[kCGImagePropertyPixelWidth] as? Int
        let height = properties?[kCGImagePropertyPixelHeight] as? Int
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: thumbnailPixels,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            return (nil, width, height)
        }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output as CFMutableData, UTType.png.identifier as CFString, 1, nil) else {
            return (nil, width, height)
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return (nil, width, height) }
        return (output as Data, width, height)
    }

    // MARK: - Identity

    /// The same text copied from two apps is one entry; so is the same image or the same set of files.
    public static func dedupKey(kind: ClipKind, payload: ClipPayload, text: String) -> String {
        var hasher = SHA256()
        switch kind {
        case .text, .richText:
            hasher.update(data: Data("text\u{0}".utf8))
            hasher.update(data: Data(text.utf8))
        case .file:
            hasher.update(data: Data("file\u{0}".utf8))
            for url in fileURLs(in: payload) {
                hasher.update(data: Data(url.absoluteString.utf8))
                hasher.update(data: Data([0]))
            }
        case .image:
            hasher.update(data: Data("image\u{0}".utf8))
            hasher.update(data: imageData(in: payload) ?? Data())
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}
