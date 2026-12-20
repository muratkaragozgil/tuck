import AppKit
import Testing
@testable import TuckCore

func textPayload(_ text: String, rtf: Bool = false) -> ClipPayload {
    var reps = [Representation(type: PasteboardTypes.string, data: Data(text.utf8))]
    if rtf {
        let attributed = NSAttributedString(string: text)
        let data = try! attributed.data(from: NSRange(location: 0, length: attributed.length),
                                        documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
        reps.append(Representation(type: PasteboardTypes.rtf, data: data))
    }
    return ClipPayload(items: [reps])
}

func textItem(_ text: String, at seconds: TimeInterval) -> ClipItem {
    ClipFactory.makeItem(payload: textPayload(text), sourceBundleID: nil, sourceAppName: nil, now: Date(timeIntervalSince1970: seconds))
}

@Suite("History")
struct HistoryTests {
    @Test("Newest copies come first")
    func ordering() {
        var history = History()
        history.insert(textItem("bir", at: 1), limit: 10)
        history.insert(textItem("iki", at: 2), limit: 10)
        #expect(history.items.map(\.title) == ["iki", "bir"])
    }

    @Test("Copying the same text again moves it to the top instead of adding a duplicate")
    func dedup() {
        var history = History()
        let first = textItem("aynı", at: 1)
        history.insert(first, limit: 10)
        history.insert(textItem("başka", at: 2), limit: 10)
        let (outcome, evicted) = history.insert(textItem("aynı", at: 3), limit: 10)
        #expect(outcome == .updated(first.id))
        #expect(evicted.isEmpty)
        #expect(history.items.count == 2)
        #expect(history.items[0].id == first.id)
        #expect(history.items[0].copyCount == 2)
    }

    @Test("The same text with and without formatting is one entry")
    func dedupAcrossFormats() {
        let plain = ClipFactory.makeItem(payload: textPayload("kod"), sourceBundleID: nil, sourceAppName: nil)
        let rich = ClipFactory.makeItem(payload: textPayload("kod", rtf: true), sourceBundleID: nil, sourceAppName: nil)
        #expect(plain.contentHash == rich.contentHash)
        #expect(rich.kind == .richText)
    }

    @Test("The limit drops the oldest unpinned entries and never a pinned one")
    func limitSparesPinned() {
        var history = History()
        let old = textItem("eski", at: 1)
        history.insert(old, limit: 2)
        history.setPinned(true, id: old.id, at: Date(timeIntervalSince1970: 1))
        let a = textItem("a", at: 2)
        history.insert(a, limit: 2)
        history.insert(textItem("b", at: 3), limit: 2)
        let (_, evicted) = history.insert(textItem("c", at: 4), limit: 2)
        #expect(evicted == [a.id])
        #expect(history.items.map(\.title) == ["eski", "c", "b"])
    }

    @Test("Pinned entries stay on top in the order they were pinned")
    func pinOrder() {
        var history = History()
        let one = textItem("bir", at: 1)
        let two = textItem("iki", at: 2)
        history.insert(one, limit: 10)
        history.insert(two, limit: 10)
        history.insert(textItem("üç", at: 3), limit: 10)
        history.setPinned(true, id: one.id, at: Date(timeIntervalSince1970: 10))
        history.setPinned(true, id: two.id, at: Date(timeIntervalSince1970: 11))
        #expect(history.items.map(\.title) == ["bir", "iki", "üç"])
        history.setPinned(false, id: one.id, at: Date())
        #expect(history.items.map(\.title) == ["iki", "üç", "bir"])
    }

    @Test("Expired entries go, pinned ones stay")
    func purge() {
        var history = History()
        let old = textItem("eski", at: 1)
        let pinned = textItem("sabit", at: 2)
        history.insert(old, limit: 10)
        history.insert(pinned, limit: 10)
        history.insert(textItem("yeni", at: 100), limit: 10)
        history.setPinned(true, id: pinned.id, at: Date())
        let removed = history.purge(olderThan: Date(timeIntervalSince1970: 50))
        #expect(removed == [old.id])
        #expect(Set(history.items.map(\.title)) == ["sabit", "yeni"])
    }

    @Test("Clearing keeps pinned entries unless asked not to")
    func clear() {
        var history = History()
        let pinned = textItem("sabit", at: 1)
        history.insert(pinned, limit: 10)
        history.insert(textItem("geçici", at: 2), limit: 10)
        history.setPinned(true, id: pinned.id, at: Date())
        #expect(history.removeAll(keepPinned: true).count == 1)
        #expect(history.items.map(\.title) == ["sabit"])
        #expect(history.removeAll(keepPinned: false) == [pinned.id])
        #expect(history.items.isEmpty)
    }

    @Test("Using an entry moves it to the top")
    func markUsed() {
        var history = History()
        let first = textItem("bir", at: 1)
        history.insert(first, limit: 10)
        history.insert(textItem("iki", at: 2), limit: 10)
        history.markUsed(id: first.id, at: Date(timeIntervalSince1970: 3))
        #expect(history.items.first?.id == first.id)
        #expect(history.items.first?.copyCount == 2)
    }
}

@Suite("Search")
struct SearchTests {
    let items = [
        textItem("git push origin main", at: 5),
        textItem("Işık İSTANBUL'da yandı", at: 4),
        textItem("ssh staging-box", at: 3),
        textItem("Çok güzel bir gün", at: 2),
    ]

    func titles(_ query: String) -> [String] {
        Search.filter(items, query: query, index: SearchIndex()).map(\.title)
    }

    @Test("Every word must appear, in any order")
    func words() {
        #expect(titles("main push") == ["git push origin main"])
    }

    @Test("Case and Turkish letters do not matter")
    func turkish() {
        #expect(titles("isik istanbul") == ["Işık İSTANBUL'da yandı"])
        #expect(titles("cok guzel") == ["Çok güzel bir gün"])
        #expect(titles("ÇOK") == ["Çok güzel bir gün"])
    }

    @Test("Letters in order find a title after the exact matches")
    func fuzzy() {
        #expect(titles("stgbx") == ["ssh staging-box"])
    }

    @Test("An empty query returns everything")
    func empty() {
        #expect(titles("  ").count == items.count)
    }
}
