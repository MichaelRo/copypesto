// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation

/// Caches an expanded `XWingMLKEM768X25519.PrivateKey` inside a `Sendable` box that compiles under macOS 15 / iOS 18.
public struct XWingPrivateKeyBox: Sendable, Equatable {
    private let storage: any Sendable
    public let publicKeyBytes: Data
    public let integrityCheckedRepresentation: Data

    @available(macOS 26.0, iOS 26.0, *)
    public init() throws {
        let key = try XWingMLKEM768X25519.PrivateKey.generate()
        storage = key
        publicKeyBytes = Data(key.publicKey.rawRepresentation)
        integrityCheckedRepresentation = Data(key.integrityCheckedRepresentation)
    }

    @available(macOS 26.0, iOS 26.0, *)
    public init(integrityCheckedRepresentation data: Data) throws {
        let key = try XWingMLKEM768X25519.PrivateKey(integrityCheckedRepresentation: Data(data))
        storage = key
        publicKeyBytes = Data(key.publicKey.rawRepresentation)
        integrityCheckedRepresentation = Data(key.integrityCheckedRepresentation)
    }

    @available(macOS 26.0, iOS 26.0, *)
    func rawKey() throws -> XWingMLKEM768X25519.PrivateKey {
        guard let key = storage as? XWingMLKEM768X25519.PrivateKey else {
            throw PostQuantumError.invalidKey
        }
        return key
    }

    public static func == (lhs: XWingPrivateKeyBox, rhs: XWingPrivateKeyBox) -> Bool {
        lhs.publicKeyBytes == rhs.publicKeyBytes
            && lhs.integrityCheckedRepresentation == rhs.integrityCheckedRepresentation
    }
}
