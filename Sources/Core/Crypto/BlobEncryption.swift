// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation
import Security
import Synchronization

/// AES-GCM-256 envelope for `ClipboardBlob` payloads. See ADR 0002.
///
/// The symmetric key is generated once per install and stored in the Keychain.
/// The key is not wrapped by the Secure Enclave (ADR 0002). The Keychain item is created with
/// `kSecAttrAccessibleWhenUnlockedThisDeviceOnly`.
///
/// On a fresh install: the first call to `loadOrCreateKey()` generates a new key.
/// On subsequent launches: the same key is loaded. If the user signs into a different
/// Apple ID, the Keychain item won't transfer and all blobs become unrecoverable —
/// this is documented in the privacy settings pane.
public struct BlobEncryption: Sendable {
    public enum Error: Swift.Error, Equatable, Sendable {
        case keychainAccessFailed(OSStatus)
        case decryptionFailed
        case invalidNonce
        case keyMissing
    }

    public struct EncryptedEnvelope: Sendable, Equatable {
        public let ciphertext: Data
        public let nonce: Data

        public init(ciphertext: Data, nonce: Data) {
            self.ciphertext = ciphertext
            self.nonce = nonce
        }
    }

    public init() {}

    public enum Field: String, Sendable {
        case blob
        case preview
        case metadata
        case embedding
        case tombstone
    }

    /// What a ciphertext is bound to: the item it belongs to and which of its fields it is, so a ciphertext moved to
    /// another row, or from one field to another, no longer opens.
    public static func associatedData(itemID: UUID, field: Field) -> Data {
        Data("pesto.v2|\(itemID.uuidString)|\(field.rawValue)".utf8)
    }

    public func encrypt(_ plaintext: Data, associatedData: Data? = nil) throws -> EncryptedEnvelope {
        let key = try loadOrCreateKey()
        let sealed = try Self.seal(plaintext, using: key, associatedData: associatedData)
        // The combined representation contains nonce + ciphertext + tag. We split for storage:
        // store the nonce separately, the ciphertext + tag together (so the on-disk size
        // is plaintext.size + 16 byte tag).
        let nonceBytes = sealed.nonce.withUnsafeBytes { Data($0) }
        // Normalize to startIndex=0: sealed.ciphertext and .tag are slices of CryptoKit's
        // internal combined buffer (startIndex == nonceLength). Without normalization,
        // the resulting Data has a non-zero startIndex that causes subscript traps on macOS 26.
        let cipherAndTag = Data(sealed.ciphertext) + Data(sealed.tag)
        return EncryptedEnvelope(ciphertext: cipherAndTag, nonce: nonceBytes)
    }

    static func seal(_ plaintext: Data, using key: SymmetricKey, associatedData: Data?) throws -> AES.GCM.SealedBox {
        guard let associatedData else { return try AES.GCM.seal(plaintext, using: key) }
        return try AES.GCM.seal(plaintext, using: key, authenticating: associatedData)
    }

    static func open(_ sealed: AES.GCM.SealedBox, using key: SymmetricKey, associatedData: Data?) throws -> Data {
        guard let associatedData else { return try AES.GCM.open(sealed, using: key) }
        return try AES.GCM.open(sealed, using: key, authenticating: associatedData)
    }

    public func decrypt(_ envelope: EncryptedEnvelope, associatedData: Data? = nil) throws -> Data {
        try Self.unseal(envelope, using: storedKey(), associatedData: associatedData)
    }

    static func unseal(_ envelope: EncryptedEnvelope, using key: SymmetricKey, associatedData: Data?) throws -> Data {
        guard let nonce = try? AES.GCM.Nonce(data: envelope.nonce) else {
            throw Error.invalidNonce
        }
        // Reverse the split done in encrypt(): last 16 bytes are the tag.
        guard envelope.ciphertext.count >= 16 else { throw Error.decryptionFailed }
        let tag = envelope.ciphertext.suffix(16)
        let cipher = envelope.ciphertext.prefix(envelope.ciphertext.count - 16)
        let sealed = try AES.GCM.SealedBox(nonce: nonce, ciphertext: cipher, tag: tag)
        do {
            return try open(sealed, using: key, associatedData: associatedData)
        } catch {
            throw Error.decryptionFailed
        }
    }

    // MARK: - Keychain

    /// Stores a freshly made key. When an item already exists (a second process, or an item `loadKey` could not
    /// read), the stored key is the one in use, never the new one, which no future launch could find.
    static func mintOrAdopt(
        newKey: SymmetricKey,
        add: (Data) -> OSStatus,
        load: () throws -> Data?
    ) throws
    -> SymmetricKey {
        let status = add(newKey.withUnsafeBytes { Data($0) })
        switch status {
        case errSecSuccess:
            return newKey
        case errSecDuplicateItem:
            guard let stored = try load() else { throw Error.keychainAccessFailed(status) }
            return SymmetricKey(data: stored)
        default:
            throw Error.keychainAccessFailed(status)
        }
    }

    private static let isolatedKeyCache = Mutex<[String: SymmetricKey]>([:])

    /// A key derived from the test session, or nil in a normal launch. Deterministic per session so
    /// data written before an app relaunch can still be decrypted; never stored in the Keychain.
    static func isolatedKey(for configuration: RuntimeConfiguration) -> SymmetricKey? {
        guard configuration.mode != .normal else { return nil }
        let keyTag = configuration.seedKeySession ?? configuration.session
        return isolatedKeyCache.withLock { cache in
            if let cached = cache[keyTag] { return cached }
            let digest = SHA256.hash(data: Data("io.pesto.isolated-key.\(keyTag)".utf8))
            let key = SymmetricKey(data: Data(digest))
            cache[keyTag] = key
            return key
        }
    }

    /// True when a usable key exists: the in-memory test key, or the Keychain item in a normal launch.
    public static var isKeyAvailable: Bool {
        isolatedKey(for: RuntimeConfiguration.current) != nil || HistoryKeyVault.shared.holdsKey
    }

    public enum KeyResolution: Equatable {
        case use(SymmetricKey)
        case mint
    }

    /// While locked, a missing key is an error rather than a cue to mint a new one: the data it
    /// protected would silently become unreadable.
    public static func resolve(existing: SymmetricKey?, mintingLocked: Bool) throws -> KeyResolution {
        if let existing { return .use(existing) }
        if mintingLocked { throw Error.keyMissing }
        return .mint
    }

    public static func setMintingLocked(_ locked: Bool) {
        HistoryKeyVault.shared.setMintingLocked(locked)
    }

    /// From launch until `historyKeyAccess` finds the key that opens the history, or minting is allowed.
    public static func waitForSettling() {
        HistoryKeyVault.shared.waitForSettling()
    }

    /// The history that no key opens is being given up, so none of the stored keys becomes the next one's.
    public static func startOver() throws {
        if isolatedKey(for: RuntimeConfiguration.current) == nil { try HistoryKeyVault.shared.startOver() }
    }

    public static func historyKeyAccess(sample: HistoryKeySample) -> HistoryKeyAccess {
        guard let isolated = isolatedKey(for: RuntimeConfiguration.current) else {
            return HistoryKeyVault.shared.access(sample: sample)
        }
        return sample.opens(isolated) == false ? .opensNothing : .ready
    }

    public func loadOrCreateKey() throws -> SymmetricKey {
        try Self.isolatedKey(for: RuntimeConfiguration.current) ?? HistoryKeyVault.shared.key(minting: true)
    }

    /// For reading: what is sealed already has a key, so none is ever made for it.
    static func currentStoredKey() throws -> SymmetricKey {
        if let isolated = isolatedKey(for: RuntimeConfiguration.current) { return isolated }
        return try HistoryKeyVault.shared.key(minting: false)
    }

    private func storedKey() throws -> SymmetricKey {
        try Self.currentStoredKey()
    }

    /// Replaces the install key with a new random one and uses it from now on. Everything sealed under the old key can
    /// no longer be opened, which is the point: Clear Everything deletes the rows, but SQLite leaves their bytes in
    /// freed pages and the write-ahead log until they are reused, so the only way to make those bytes unreadable is to
    /// change the key. A test or UI-test launch keeps its fixed session key.
    public func rotateKey() throws {
        if Self.isolatedKey(for: RuntimeConfiguration.current) != nil { return }
        try HistoryKeyVault.shared.rotate()
    }

    /// Stores `newKey` over the existing item, or adds it when there is none (a Keychain that lost the item between the
    /// delete and the clear), and returns it only once the Keychain has it, so memory never holds a key no launch can
    /// find.
    static func replaceKey(
        newKey: SymmetricKey,
        update: (Data) -> OSStatus,
        add: (Data) -> OSStatus
    ) throws
    -> SymmetricKey {
        let data = newKey.withUnsafeBytes { Data($0) }
        var status = update(data)
        if status == errSecItemNotFound { status = add(data) }
        guard status == errSecSuccess else { throw Error.keychainAccessFailed(status) }
        return newKey
    }
}

/// Test-friendly variant that takes the key explicitly. Production code uses `BlobEncryption`.
public struct BlobEncryptionWithKey: Sendable {
    public let key: SymmetricKey

    public init(key: SymmetricKey) {
        self.key = key
    }

    public func encrypt(_ plaintext: Data, associatedData: Data? = nil) throws -> BlobEncryption.EncryptedEnvelope {
        let sealed = try BlobEncryption.seal(plaintext, using: key, associatedData: associatedData)
        let nonceBytes = sealed.nonce.withUnsafeBytes { Data($0) }
        return BlobEncryption.EncryptedEnvelope(
            ciphertext: Data(sealed.ciphertext) + Data(sealed.tag),
            nonce: nonceBytes
        )
    }

    public func decrypt(_ envelope: BlobEncryption.EncryptedEnvelope, associatedData: Data? = nil) throws -> Data {
        guard let nonce = try? AES.GCM.Nonce(data: envelope.nonce) else {
            throw BlobEncryption.Error.invalidNonce
        }
        guard envelope.ciphertext.count >= 16 else { throw BlobEncryption.Error.decryptionFailed }
        let tag = envelope.ciphertext.suffix(16)
        let cipher = envelope.ciphertext.prefix(envelope.ciphertext.count - 16)
        let sealed = try AES.GCM.SealedBox(nonce: nonce, ciphertext: cipher, tag: tag)
        do {
            return try BlobEncryption.open(sealed, using: key, associatedData: associatedData)
        } catch {
            throw BlobEncryption.Error.decryptionFailed
        }
    }
}

public enum KeyStartupDecision: Equatable, Sendable {
    case ready
    case freshInstall
    case keyMissingWithExistingData
    case keychainUnavailable
    case keyDoesNotOpenHistory

    /// A key that is there and could not be read says nothing about the history, and must never lead to an offer to
    /// delete it.
    static func judge(_ access: HistoryKeyAccess, encryptedRowCount: Int) -> KeyStartupDecision {
        switch access {
        case .ready: .ready
        case .absent: encryptedRowCount > 0 ? .keyMissingWithExistingData : .freshInstall
        case .opensNothing: encryptedRowCount > 0 ? .keyDoesNotOpenHistory : .ready
        case .needsApproval, .locked, .unavailable: .keychainUnavailable
        }
    }
}
