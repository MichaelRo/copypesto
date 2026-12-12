// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation

/// The inbox's classical X25519 private key paired with its companion X-Wing key on OS 26+.
public struct InboxPrivateKeyPair: Sendable {
    public let classical: Curve25519.KeyAgreement.PrivateKey
    public let postQuantum: XWingPrivateKeyBox?

    public init(classical: Curve25519.KeyAgreement.PrivateKey, postQuantum: XWingPrivateKeyBox? = nil) {
        self.classical = classical
        self.postQuantum = postQuantum
    }
}

/// The inbox's private key: a this-device Keychain item of the app alone (`KeychainSecretStore` stores it
/// when-unlocked, this device only, never synchronized). The share extension never reads it.
public struct InboxKeyStore: Sendable {
    private let secrets: any SecretStoring

    public init(secrets: any SecretStoring = KeychainSecretStore()) {
        self.secrets = secrets
    }

    public func privateKey() throws -> Curve25519.KeyAgreement.PrivateKey? {
        try secrets.read(service: AppIdentity.keychainService, account: AppIdentity.inboxKeyAccount)
            .map { try Curve25519.KeyAgreement.PrivateKey(rawRepresentation: Data($0)) }
    }

    /// The stored key, or a new one. A write that met an existing item adopts what is stored, never the key it made.
    public func loadOrCreate() throws -> Curve25519.KeyAgreement.PrivateKey {
        if let stored = try privateKey() { return stored }
        let created = Curve25519.KeyAgreement.PrivateKey()
        try secrets.write(
            Data(created.rawRepresentation), service: AppIdentity.keychainService, account: AppIdentity.inboxKeyAccount
        )
        guard let stored = try privateKey() else { throw InboxError.noKey }
        return stored
    }

    public func postQuantumPrivateKey() throws -> XWingPrivateKeyBox? {
        guard #available(macOS 26.0, iOS 26.0, *) else { return nil }
        let account = AppIdentity.inboxPQKeyAccount
        guard let raw = try secrets.read(service: AppIdentity.keychainService, account: account) else {
            return nil
        }
        return try XWingPrivateKeyBox(integrityCheckedRepresentation: Data(raw))
    }

    /// Loads or creates both the classical X25519 key and, on OS 26+, the companion X-Wing key.
    public func loadOrCreatePair(includePostQuantum: Bool = PostQuantumSupport.isAvailable) throws
        -> InboxPrivateKeyPair
    {
        let classical = try loadOrCreate()
        guard includePostQuantum, #available(macOS 26.0, iOS 26.0, *) else {
            return InboxPrivateKeyPair(classical: classical, postQuantum: nil)
        }
        if let existing = try postQuantumPrivateKey() {
            return InboxPrivateKeyPair(classical: classical, postQuantum: existing)
        }
        let created = try XWingPrivateKeyBox()
        try secrets.write(
            created.integrityCheckedRepresentation,
            service: AppIdentity.keychainService,
            account: AppIdentity.inboxPQKeyAccount
        )
        guard let stored = try postQuantumPrivateKey() else { throw InboxError.noKey }
        return InboxPrivateKeyPair(classical: classical, postQuantum: stored)
    }
}
