import CryptoKit
import Foundation
import Security

public enum SealError: Error, Equatable {
    case notATuckFile
}

/// AES-256-GCM. Every file is sealed with a context string (its own name) as authenticated data,
/// so a file cannot be swapped for another without the swap being detected.
public struct Sealer: Sendable {
    static let magic = Data("TUCK\u{1}".utf8)
    private let key: SymmetricKey

    public init(key: SymmetricKey) {
        self.key = key
    }

    public func seal(_ plaintext: Data, context: String) throws -> Data {
        let box = try AES.GCM.seal(plaintext, using: key, authenticating: Data(context.utf8))
        guard let combined = box.combined else { throw CryptoKitError.incorrectParameterSize }
        return Sealer.magic + combined
    }

    public func open(_ sealed: Data, context: String) throws -> Data {
        guard sealed.starts(with: Sealer.magic) else { throw SealError.notATuckFile }
        let box = try AES.GCM.SealedBox(combined: Data(sealed.dropFirst(Sealer.magic.count)))
        return try AES.GCM.open(box, using: key, authenticating: Data(context.utf8))
    }
}

public protocol KeyProvider: Sendable {
    func loadKey(createIfMissing: Bool) throws -> SymmetricKey
    func deleteKey() throws
}

public enum KeychainError: Error, Equatable {
    case status(OSStatus)
    case malformedKey
}

/// Keeps the history key as a generic password in the login keychain. It never leaves the Mac:
/// the item is not synchronizable, and only this app's signature may read it without asking.
public struct KeychainKeyProvider: KeyProvider {
    public let service: String
    public let account: String

    public init(service: String, account: String) {
        self.service = service
        self.account = account
    }

    private var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
    }

    public func loadKey(createIfMissing: Bool) throws -> SymmetricKey {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecSuccess {
            guard let data = result as? Data, data.count == 32 else { throw KeychainError.malformedKey }
            return SymmetricKey(data: data)
        }
        guard status == errSecItemNotFound, createIfMissing else { throw KeychainError.status(status) }

        let key = SymmetricKey(size: .bits256)
        var add = baseQuery
        add[kSecValueData as String] = key.withUnsafeBytes { Data($0) }
        add[kSecAttrLabel as String] = "Tuck history key"
        add[kSecAttrDescription as String] = "Encrypts Tuck’s clipboard history"
        let addStatus = SecItemAdd(add as CFDictionary, nil)
        guard addStatus == errSecSuccess else { throw KeychainError.status(addStatus) }
        return key
    }

    public func deleteKey() throws {
        let status = SecItemDelete(baseQuery as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw KeychainError.status(status) }
    }
}

/// A key held in memory only: for tests, and for nothing else.
public struct EphemeralKeyProvider: KeyProvider {
    private let key: SymmetricKey

    public init(key: SymmetricKey = SymmetricKey(size: .bits256)) {
        self.key = key
    }

    public func loadKey(createIfMissing: Bool) throws -> SymmetricKey { key }
    public func deleteKey() throws {}
}
