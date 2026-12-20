import Foundation

/// The ordered list of entries. Pinned entries come first, in the order they were pinned;
/// the rest follow, most recently copied first.
public struct History: Sendable, Equatable {
    public private(set) var items: [ClipItem]

    public enum Outcome: Equatable, Sendable {
        /// A new entry was added.
        case inserted(UUID)
        /// The copy matched an existing entry, which moved to the top; its payload must be replaced.
        case updated(UUID)

        public var id: UUID {
            switch self {
            case .inserted(let id), .updated(let id): id
            }
        }
    }

    public init(items: [ClipItem] = []) {
        self.items = items
        sort()
    }

    public func item(id: UUID) -> ClipItem? {
        items.first { $0.id == id }
    }

    /// Adds a copy, or moves the entry it repeats to the top. Returns the entries that fell off the end.
    @discardableResult
    public mutating func insert(_ new: ClipItem, limit: Int) -> (outcome: Outcome, evicted: [UUID]) {
        if let index = items.firstIndex(where: { $0.contentHash == new.contentHash }) {
            var existing = items[index]
            existing.lastCopiedAt = new.lastCopiedAt
            existing.copyCount += 1
            existing.kind = new.kind
            existing.title = new.title
            existing.searchText = new.searchText
            existing.thumbnail = new.thumbnail
            existing.imageWidth = new.imageWidth
            existing.imageHeight = new.imageHeight
            existing.sourceBundleID = new.sourceBundleID
            existing.sourceAppName = new.sourceAppName
            existing.byteCount = new.byteCount
            items[index] = existing
            sort()
            return (.updated(existing.id), [])
        }
        items.append(new)
        sort()
        return (.inserted(new.id), trim(limit: limit))
    }

    /// Keeps at most `limit` unpinned entries, dropping the oldest. Pinned entries never count.
    @discardableResult
    public mutating func trim(limit: Int) -> [UUID] {
        let unpinned = items.filter { !$0.isPinned }
        let keep = max(limit, 0)
        guard unpinned.count > keep else { return [] }
        let dropped = Set(unpinned[keep...].map(\.id))
        items.removeAll { dropped.contains($0.id) }
        return Array(dropped)
    }

    /// Records that the entry was pasted or copied again from the history.
    public mutating func markUsed(id: UUID, at date: Date) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].lastCopiedAt = date
        items[index].copyCount += 1
        sort()
    }

    public mutating func setPinned(_ pinned: Bool, id: UUID, at date: Date) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].pinnedAt = pinned ? (items[index].pinnedAt ?? date) : nil
        sort()
    }

    @discardableResult
    public mutating func remove(id: UUID) -> Bool {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return false }
        items.remove(at: index)
        return true
    }

    /// Removes every entry, or every unpinned one. Returns what was removed.
    public mutating func removeAll(keepPinned: Bool) -> [UUID] {
        let removed = items.filter { !keepPinned || !$0.isPinned }.map(\.id)
        let removedSet = Set(removed)
        items.removeAll { removedSet.contains($0.id) }
        return removed
    }

    /// Removes unpinned entries last copied before `cutoff`.
    public mutating func purge(olderThan cutoff: Date) -> [UUID] {
        let removed = items.filter { !$0.isPinned && $0.lastCopiedAt < cutoff }.map(\.id)
        let removedSet = Set(removed)
        items.removeAll { removedSet.contains($0.id) }
        return removed
    }

    private mutating func sort() {
        items.sort { a, b in
            switch (a.pinnedAt, b.pinnedAt) {
            case let (pinnedA?, pinnedB?): pinnedA < pinnedB
            case (.some, .none): true
            case (.none, .some): false
            case (.none, .none): a.lastCopiedAt > b.lastCopiedAt
            }
        }
    }
}
