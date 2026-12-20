import Foundation

/// Stores the history on disk, every byte of it encrypted:
///
///     <directory>/index.tuck          the list of entries (titles, search text, thumbnails)
///     <directory>/items/<uuid>.tuck   one file per entry with everything that was copied
///
/// The directory is 0700, the files 0600, and the directory is excluded from Time Machine.
/// Nothing in it is readable without the key in the keychain.
public final class HistoryStore: @unchecked Sendable {
    // Safe to share across threads: every stored property is immutable, and the app
    // calls this class from one serial queue only.
    public let directory: URL
    private let sealer: Sealer

    private struct IndexFile: Codable {
        var version: Int
        var items: [ClipItem]
    }

    private static let indexVersion = 1

    public init(directory: URL, sealer: Sealer) throws {
        self.directory = directory
        self.sealer = sealer
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: itemsDirectory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        try fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
        try fileManager.setAttributes([.posixPermissions: 0o700], ofItemAtPath: itemsDirectory.path)
        var url = directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try url.setResourceValues(values)
    }

    var indexURL: URL { directory.appendingPathComponent("index.tuck") }
    var itemsDirectory: URL { directory.appendingPathComponent("items", isDirectory: true) }

    func payloadURL(_ id: UUID) -> URL {
        itemsDirectory.appendingPathComponent(id.uuidString + ".tuck")
    }

    /// Nil when there is no index yet. Throws when there is one this key cannot open.
    public func loadIndex() throws -> [ClipItem]? {
        guard FileManager.default.fileExists(atPath: indexURL.path) else { return nil }
        let sealed = try Data(contentsOf: indexURL)
        let plain = try sealer.open(sealed, context: "index")
        return try PropertyListDecoder().decode(IndexFile.self, from: plain).items
    }

    public func saveIndex(_ items: [ClipItem]) throws {
        let plain = try Self.encoder.encode(IndexFile(version: Self.indexVersion, items: items))
        try write(try sealer.seal(plain, context: "index"), to: indexURL)
    }

    public func savePayload(_ payload: ClipPayload, id: UUID) throws {
        let plain = try Self.encoder.encode(payload)
        try write(try sealer.seal(plain, context: "item:" + id.uuidString), to: payloadURL(id))
    }

    public func loadPayload(id: UUID) throws -> ClipPayload {
        let sealed = try Data(contentsOf: payloadURL(id))
        let plain = try sealer.open(sealed, context: "item:" + id.uuidString)
        return try PropertyListDecoder().decode(ClipPayload.self, from: plain)
    }

    public func deletePayload(id: UUID) {
        try? FileManager.default.removeItem(at: payloadURL(id))
    }

    /// Deletes payload files no entry refers to (left behind by a crash between two writes).
    public func removeOrphans(keeping ids: Set<UUID>) {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: itemsDirectory.path)) ?? []
        for name in names {
            let stem = (name as NSString).deletingPathExtension
            if let id = UUID(uuidString: stem), ids.contains(id) { continue }
            try? FileManager.default.removeItem(at: itemsDirectory.appendingPathComponent(name))
        }
    }

    /// Deletes everything stored, keeping the (empty) directories.
    public func deleteAll() {
        try? FileManager.default.removeItem(at: indexURL)
        removeOrphans(keeping: [])
    }

    private static var encoder: PropertyListEncoder {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        return encoder
    }

    private func write(_ data: Data, to url: URL) throws {
        try data.write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}
