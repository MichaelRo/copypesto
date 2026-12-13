// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation

/// Caches an expanded `MLDSA65.PrivateKey` inside a `Sendable` box that compiles under macOS 15 / iOS 18.
public struct MLDSA65PrivateKeyBox: Sendable, Equatable {
    private let storage: any Sendable
    public let publicKeyBytes: Data
    public let integrityCheckedRepresentation: Data

    @available(macOS 26.0, iOS 26.0, *)
    public init() throws {
        let key = try MLDSA65.PrivateKey()
        storage = key
        publicKeyBytes = Data(key.publicKey.rawRepresentation)
        integrityCheckedRepresentation = Data(key.integrityCheckedRepresentation)
    }

    @available(macOS 26.0, iOS 26.0, *)
    public init(integrityCheckedRepresentation data: Data) throws {
        let key = try MLDSA65.PrivateKey(integrityCheckedRepresentation: Data(data))
        storage = key
        publicKeyBytes = Data(key.publicKey.rawRepresentation)
        integrityCheckedRepresentation = Data(key.integrityCheckedRepresentation)
    }

    public func signature(for data: Data, context: Data) throws -> Data {
        guard #available(macOS 26.0, iOS 26.0, *) else { throw PostQuantumError.unavailable }
        guard let key = storage as? MLDSA65.PrivateKey else { throw PostQuantumError.invalidKey }
        let sig = try Data(key.signature(for: Data(data), context: Data(context)))
        guard sig.count == PostQuantumSupport.mldsa65SignatureBytes else {
            throw PostQuantumError.invalidSignature
        }
        return sig
    }

    public static func == (lhs: MLDSA65PrivateKeyBox, rhs: MLDSA65PrivateKeyBox) -> Bool {
        lhs.publicKeyBytes == rhs.publicKeyBytes
            && lhs.integrityCheckedRepresentation == rhs.integrityCheckedRepresentation
    }
}
