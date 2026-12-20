import Foundation

public enum Search {
    /// Case, accent and width blind, and Turkish-friendly: "isik" finds "Işık", "istanbul" finds "İSTANBUL".
    public static func normalize(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .replacingOccurrences(of: "ı", with: "i")
    }

    /// Entries containing every word of the query come first, in history order.
    /// After them, entries whose title holds the query's letters in order, closest first.
    public static func filter(_ items: [ClipItem], query: String, index: SearchIndex) -> [ClipItem] {
        let normalized = normalize(query).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !normalized.isEmpty else { return items }
        let terms = normalized.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        let compact = terms.joined()

        var exact: [ClipItem] = []
        var fuzzy: [(item: ClipItem, score: Int)] = []
        for item in items {
            let keys = index.keys(for: item)
            if terms.allSatisfy({ keys.full.contains($0) }) {
                exact.append(item)
            } else if compact.count >= 2, let score = fuzzyScore(compact, in: keys.title), score <= compact.count * 3 {
                fuzzy.append((item, score))
            }
        }
        return exact + fuzzy.sorted { $0.score < $1.score }.map(\.item)
    }

    /// Lower is better; nil when the letters do not all appear in order.
    static func fuzzyScore(_ needle: String, in haystack: String) -> Int? {
        var score = 0
        var searchFrom = haystack.startIndex
        var previous: String.Index?
        for character in needle {
            guard let found = haystack[searchFrom...].firstIndex(of: character) else { return nil }
            if let previous {
                score += haystack.distance(from: previous, to: found) - 1
            } else {
                score += haystack.distance(from: haystack.startIndex, to: found) / 8
            }
            previous = found
            searchFrom = haystack.index(after: found)
        }
        return score
    }
}

/// Normalized search keys, computed once per entry rather than on every keystroke.
public final class SearchIndex {
    private var cache: [UUID: (hash: String, full: String, title: String)] = [:]

    public init() {}

    func keys(for item: ClipItem) -> (full: String, title: String) {
        if let cached = cache[item.id], cached.hash == item.contentHash {
            return (cached.full, cached.title)
        }
        let title = Search.normalize(item.title)
        let full = Search.normalize([item.title, item.searchText, item.sourceAppName ?? ""].joined(separator: "\n"))
        cache[item.id] = (item.contentHash, full, title)
        return (full, title)
    }

    public func prune(keeping ids: Set<UUID>) {
        cache = cache.filter { ids.contains($0.key) }
    }
}
