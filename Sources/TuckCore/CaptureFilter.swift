import Foundation

/// What may be captured, as the user set it in Settings.
public struct CaptureRules: Sendable, Equatable {
    public var ignoredTypes: Set<String>
    public var ignoredBundleIDs: Set<String>
    public var ignoreRemoteClipboard: Bool
    public var captureRichText: Bool
    public var captureImages: Bool
    public var captureFiles: Bool
    public var maxItemBytes: Int

    public init(
        ignoredTypes: Set<String> = Set(PasteboardTypes.defaultIgnored),
        ignoredBundleIDs: Set<String> = [],
        ignoreRemoteClipboard: Bool = false,
        captureRichText: Bool = true,
        captureImages: Bool = true,
        captureFiles: Bool = true,
        maxItemBytes: Int = 10 * 1024 * 1024
    ) {
        self.ignoredTypes = ignoredTypes
        self.ignoredBundleIDs = ignoredBundleIDs
        self.ignoreRemoteClipboard = ignoreRemoteClipboard
        self.captureRichText = captureRichText
        self.captureImages = captureImages
        self.captureFiles = captureFiles
        self.maxItemBytes = maxItemBytes
    }
}

public enum SkipReason: Error, Equatable, Sendable {
    case ignoredType(String)
    case ignoredApp(String)
    case remoteClipboard
    case filesDisabled
    case empty
    case tooLarge(Int)
}

public enum CaptureFilter {
    /// Decides from the pasteboard's types and the app in front alone, before a single byte is read,
    /// so a concealed password is skipped without ever being loaded into Tuck's memory.
    public static func preflight(types: [String], sourceBundleID: String?, rules: CaptureRules) -> SkipReason? {
        let ignored = PasteboardTypes.alwaysIgnored.union(rules.ignoredTypes)
        if let hit = types.first(where: { ignored.contains($0) }) {
            return .ignoredType(hit)
        }
        if let bundleID = sourceBundleID, rules.ignoredBundleIDs.contains(bundleID) {
            return .ignoredApp(bundleID)
        }
        if rules.ignoreRemoteClipboard, types.contains(PasteboardTypes.remoteClipboard) {
            return .remoteClipboard
        }
        if !rules.captureFiles, types.contains(PasteboardTypes.fileURL) {
            return .filesDisabled
        }
        return nil
    }

    /// The types of one pasteboard item worth reading, in the order the item offers them.
    public static func typesToRead(_ types: [String], rules: CaptureRules) -> [String] {
        var keep: [String] = []
        for type in types where isWanted(type, rules: rules) && !keep.contains(type) {
            keep.append(type)
        }
        // A PNG says everything the TIFF says, in a fraction of the bytes.
        if keep.contains(PasteboardTypes.png) {
            keep.removeAll { $0 == PasteboardTypes.tiff }
        }
        // Finder puts the file's icon next to its URL; the file is what matters.
        if keep.contains(PasteboardTypes.fileURL) {
            keep.removeAll { PasteboardTypes.images.contains($0) }
        }
        return keep
    }

    static func isWanted(_ type: String, rules: CaptureRules) -> Bool {
        if PasteboardTypes.plain.contains(type) { return true }
        if PasteboardTypes.richText.contains(type) { return rules.captureRichText }
        if PasteboardTypes.images.contains(type) { return rules.captureImages }
        if type == PasteboardTypes.fileURL { return rules.captureFiles }
        return false
    }

    /// Applies the size limit: a copy over it keeps only its plain text, if that fits, and is skipped otherwise.
    public static func fit(_ payload: ClipPayload, rules: CaptureRules) -> Result<ClipPayload, SkipReason> {
        let items = payload.items.filter { !$0.isEmpty }
        guard !items.isEmpty else { return .failure(.empty) }
        let whole = ClipPayload(items: items)
        if whole.byteCount <= rules.maxItemBytes {
            return .success(whole)
        }
        let lean = ClipPayload(items: items
            .map { $0.filter { PasteboardTypes.plain.contains($0.type) || $0.type == PasteboardTypes.fileURL } }
            .filter { !$0.isEmpty })
        if !lean.items.isEmpty, lean.byteCount <= rules.maxItemBytes {
            return .success(lean)
        }
        return .failure(.tooLarge(whole.byteCount))
    }
}
