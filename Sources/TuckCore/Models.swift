import Foundation

/// One representation of one pasteboard item: its type (a UTI such as `public.utf8-plain-text`) and its bytes.
public struct Representation: Codable, Sendable, Hashable {
    public let type: String
    public let data: Data

    public init(type: String, data: Data) {
        self.type = type
        self.data = data
    }
}

/// Everything one copy put on the pasteboard: one entry per pasteboard item
/// (copying three files in Finder makes three items), each with its representations.
public struct ClipPayload: Codable, Sendable, Equatable {
    public var items: [[Representation]]

    public init(items: [[Representation]]) {
        self.items = items
    }

    public var byteCount: Int {
        items.reduce(0) { total, item in total + item.reduce(0) { $0 + $1.data.count } }
    }

    public var allTypes: Set<String> {
        Set(items.flatMap { $0.map(\.type) })
    }

    /// The first representation of this type, looking through the items in order.
    public func firstData(ofType type: String) -> Data? {
        for item in items {
            if let match = item.first(where: { $0.type == type }) { return match.data }
        }
        return nil
    }

    /// This type's representation from every item that has one.
    public func allData(ofType type: String) -> [Data] {
        items.compactMap { item in item.first(where: { $0.type == type })?.data }
    }
}

public enum ClipKind: String, Codable, Sendable, CaseIterable {
    case text
    case richText
    case image
    case file
}

/// What the history list knows about one copy. The bytes themselves live in a `ClipPayload`,
/// stored apart and read only when the item is pasted or previewed.
public struct ClipItem: Codable, Sendable, Identifiable, Equatable {
    public let id: UUID
    public var firstCopiedAt: Date
    public var lastCopiedAt: Date
    public var copyCount: Int
    public var pinnedAt: Date?
    public var kind: ClipKind
    /// One line, at most a few hundred characters, for the list.
    public var title: String
    /// The full text the item can be found by (capped), shown in the preview.
    public var searchText: String
    /// A small PNG for image items.
    public var thumbnail: Data?
    public var imageWidth: Int?
    public var imageHeight: Int?
    public var sourceBundleID: String?
    public var sourceAppName: String?
    public var byteCount: Int
    /// Two copies with the same key are the same entry: the newer one moves it to the top.
    public var contentHash: String

    public var isPinned: Bool { pinnedAt != nil }

    public init(
        id: UUID = UUID(),
        firstCopiedAt: Date,
        lastCopiedAt: Date,
        copyCount: Int = 1,
        pinnedAt: Date? = nil,
        kind: ClipKind,
        title: String,
        searchText: String,
        thumbnail: Data? = nil,
        imageWidth: Int? = nil,
        imageHeight: Int? = nil,
        sourceBundleID: String? = nil,
        sourceAppName: String? = nil,
        byteCount: Int,
        contentHash: String
    ) {
        self.id = id
        self.firstCopiedAt = firstCopiedAt
        self.lastCopiedAt = lastCopiedAt
        self.copyCount = copyCount
        self.pinnedAt = pinnedAt
        self.kind = kind
        self.title = title
        self.searchText = searchText
        self.thumbnail = thumbnail
        self.imageWidth = imageWidth
        self.imageHeight = imageHeight
        self.sourceBundleID = sourceBundleID
        self.sourceAppName = sourceAppName
        self.byteCount = byteCount
        self.contentHash = contentHash
    }
}
