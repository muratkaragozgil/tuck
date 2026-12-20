import AppKit
import CryptoKit
import Foundation
import Testing
@testable import TuckCore

@Suite("Encryption")
struct SealerTests {
    let sealer = Sealer(key: SymmetricKey(size: .bits256))

    @Test("Sealed data opens again with the same key and context")
    func roundTrip() throws {
        let plain = Data("gizli metin".utf8)
        let sealed = try sealer.seal(plain, context: "index")
        #expect(try sealer.open(sealed, context: "index") == plain)
    }

    @Test("Sealing the same data twice gives different bytes (fresh nonce)")
    func freshNonce() throws {
        let plain = Data("aynı".utf8)
        #expect(try sealer.seal(plain, context: "x") != sealer.seal(plain, context: "x"))
    }

    @Test("A flipped bit is detected")
    func tamper() throws {
        var sealed = try sealer.seal(Data("gizli".utf8), context: "index")
        sealed[sealed.count - 1] ^= 0x01
        #expect(throws: (any Error).self) { try sealer.open(sealed, context: "index") }
    }

    @Test("A file moved under another name does not open")
    func swappedContext() throws {
        let sealed = try sealer.seal(Data("gizli".utf8), context: "item:A")
        #expect(throws: (any Error).self) { try sealer.open(sealed, context: "item:B") }
    }

    @Test("Another key cannot open it")
    func wrongKey() throws {
        let sealed = try sealer.seal(Data("gizli".utf8), context: "index")
        let other = Sealer(key: SymmetricKey(size: .bits256))
        #expect(throws: (any Error).self) { try other.open(sealed, context: "index") }
    }

    @Test("A file that is not Tuck's is refused")
    func notTuck() {
        #expect(throws: SealError.notATuckFile) { try sealer.open(Data("hello".utf8), context: "index") }
    }
}

@Suite("Store")
struct StoreTests {
    func makeStore() throws -> (HistoryStore, URL) {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("tuck-test-\(UUID().uuidString)")
        let store = try HistoryStore(directory: directory, sealer: Sealer(key: SymmetricKey(size: .bits256)))
        return (store, directory)
    }

    @Test("Index and payloads survive a round trip")
    func roundTrip() throws {
        let (store, directory) = try makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        let payload = textPayload("ssh staging-box", rtf: true)
        let item = ClipFactory.makeItem(payload: payload, sourceBundleID: "com.apple.Terminal", sourceAppName: "Terminal")

        #expect(try store.loadIndex() == nil)
        try store.savePayload(payload, id: item.id)
        try store.saveIndex([item])
        #expect(try store.loadIndex() == [item])
        #expect(try store.loadPayload(id: item.id) == payload)
    }

    @Test("Nothing on disk contains the copied text in the clear")
    func noPlaintextOnDisk() throws {
        let (store, directory) = try makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        let secret = "BU-METIN-DISKTE-ACIK-GORUNMEMELI"
        let payload = textPayload(secret, rtf: true)
        let item = ClipFactory.makeItem(payload: payload, sourceBundleID: nil, sourceAppName: nil)
        try store.savePayload(payload, id: item.id)
        try store.saveIndex([item])

        let enumerator = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: nil)!
        var filesChecked = 0
        for case let url as URL in enumerator where !url.hasDirectoryPath {
            let bytes = try Data(contentsOf: url)
            #expect(bytes.range(of: Data(secret.utf8)) == nil, "\(url.lastPathComponent) holds the text in the clear")
            #expect(bytes.range(of: Data(secret.utf16.flatMap { [UInt8($0 & 0xff), UInt8($0 >> 8)] })) == nil)
            filesChecked += 1
        }
        #expect(filesChecked == 2)
    }

    @Test("Files are 0600, directories 0700, and the folder skips backups")
    func permissions() throws {
        let (store, directory) = try makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        let item = textItem("izin", at: 1)
        try store.savePayload(textPayload("izin"), id: item.id)
        try store.saveIndex([item])

        func mode(_ url: URL) throws -> Int {
            (try FileManager.default.attributesOfItem(atPath: url.path)[.posixPermissions] as? NSNumber)?.intValue ?? -1
        }
        #expect(try mode(directory) == 0o700)
        #expect(try mode(directory.appendingPathComponent("items")) == 0o700)
        #expect(try mode(directory.appendingPathComponent("index.tuck")) == 0o600)
        #expect(try mode(directory.appendingPathComponent("items/\(item.id.uuidString).tuck")) == 0o600)
        #expect(try directory.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    }

    @Test("A store opened with another key cannot read the index")
    func otherKeyFails() throws {
        let (store, directory) = try makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        try store.saveIndex([textItem("x", at: 1)])
        let other = try HistoryStore(directory: directory, sealer: Sealer(key: SymmetricKey(size: .bits256)))
        #expect(throws: (any Error).self) { try other.loadIndex() }
    }

    @Test("Orphans and everything else can be deleted")
    func deletion() throws {
        let (store, directory) = try makeStore()
        defer { try? FileManager.default.removeItem(at: directory) }
        let keep = textItem("kalsın", at: 1)
        let orphan = textItem("yetim", at: 2)
        try store.savePayload(textPayload("kalsın"), id: keep.id)
        try store.savePayload(textPayload("yetim"), id: orphan.id)
        try store.saveIndex([keep])

        store.removeOrphans(keeping: [keep.id])
        #expect(throws: (any Error).self) { try store.loadPayload(id: orphan.id) }
        #expect(try store.loadPayload(id: keep.id) == textPayload("kalsın"))

        store.deleteAll()
        #expect(try store.loadIndex() == nil)
        #expect(try FileManager.default.contentsOfDirectory(atPath: directory.appendingPathComponent("items").path).isEmpty)
    }
}

@Suite("Clip factory")
struct ClipFactoryTests {
    @Test("Titles are one line")
    func oneLineTitle() {
        let item = ClipFactory.makeItem(payload: textPayload("  birinci satır\n\n  ikinci\tsatır  "), sourceBundleID: nil, sourceAppName: nil)
        #expect(item.title == "birinci satır ikinci satır")
        #expect(item.kind == .text)
    }

    @Test("Whitespace-only copies still get a visible title")
    func whitespaceTitle() {
        let item = ClipFactory.makeItem(payload: textPayload("   \n "), sourceBundleID: nil, sourceAppName: nil)
        #expect(item.title == "(whitespace only)")
    }

    @Test("HTML is turned into text without loading anything")
    func html() {
        let html = "<html><style>p{}</style><body><p>Merhaba &amp; hoş&nbsp;geldin</p><script>alert(1)</script><img src=\"https://example.com/x.png\"></body></html>"
        let payload = ClipPayload(items: [[Representation(type: PasteboardTypes.html, data: Data(html.utf8))]])
        #expect(ClipFactory.plainText(of: payload) == "Merhaba & hoş geldin")
        #expect(ClipFactory.kind(of: payload) == .richText)
    }

    @Test("File copies list their names and paths")
    func files() {
        let urls = [URL(fileURLWithPath: "/Users/x/a.txt"), URL(fileURLWithPath: "/Users/x/b.png")]
        let payload = ClipPayload(items: urls.map { [Representation(type: PasteboardTypes.fileURL, data: $0.dataRepresentation)] })
        let item = ClipFactory.makeItem(payload: payload, sourceBundleID: "com.apple.finder", sourceAppName: "Finder")
        #expect(item.kind == .file)
        #expect(item.title == "a.txt, b.png")
        #expect(item.searchText == "/Users/x/a.txt\n/Users/x/b.png")
    }

    @Test("Images get their size and a small thumbnail")
    func image() throws {
        let png = try #require(makePNG(width: 800, height: 600))
        let payload = ClipPayload(items: [[Representation(type: PasteboardTypes.png, data: png)]])
        let item = ClipFactory.makeItem(payload: payload, sourceBundleID: nil, sourceAppName: nil)
        #expect(item.kind == .image)
        #expect(item.title == "Image 800×600")
        let thumbnail = try #require(item.thumbnail)
        let info = ClipFactory.imageInfo(thumbnail)
        #expect(max(info.width ?? 0, info.height ?? 0) <= ClipFactory.thumbnailPixels)
    }

    func makePNG(width: Int, height: Int) -> Data? {
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
                                         samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                         bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        return rep.representation(using: .png, properties: [:])
    }
}
