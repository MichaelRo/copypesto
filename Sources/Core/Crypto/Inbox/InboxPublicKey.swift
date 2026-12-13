// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation

/// The inbox's public key as the app publishes it in the app group: anyone holding it can seal to the app, no one
/// can open with it. Version 1 holds X25519; version 2 adds X-Wing (ML-KEM-768 + X25519).
public struct InboxPublicKey: Equatable, Sendable {
    public let rawRepresentation: Data
    public let pqRawRepresentation: Data?

    private static let magic = Data("PESTOPUB".utf8)
    private static let v1Version: UInt8 = 1
    private static let v2Version: UInt8 = 2
    private static let classicalKeyBytes = 32

    public init(rawRepresentation: Data, pqRawRepresentation: Data? = nil) throws {
        let raw = Data(rawRepresentation)
        _ = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: raw)
        if let pqRawRepresentation {
            let pq = Data(pqRawRepresentation)
            guard pq.count == PostQuantumSupport.xWingPublicKeyBytes else { throw InboxError.damaged }
            if PostQuantumSupport.isAvailable {
                try PostQuantumSupport.validateXWingPublicKey(pq)
            }
            self.pqRawRepresentation = pq
        } else {
            self.pqRawRepresentation = nil
        }
        self.rawRepresentation = raw
    }

    public init(_ key: Curve25519.KeyAgreement.PublicKey) {
        rawRepresentation = Data(key.rawRepresentation)
        pqRawRepresentation = nil
    }

    public init(_ pair: InboxPrivateKeyPair) {
        rawRepresentation = Data(pair.classical.publicKey.rawRepresentation)
        pqRawRepresentation = pair.postQuantum?.publicKeyBytes
    }

    public var version: UInt8 {
        pqRawRepresentation == nil ? Self.v1Version : Self.v2Version
    }

    var agreementKey: Curve25519.KeyAgreement.PublicKey {
        get throws { try Curve25519.KeyAgreement.PublicKey(rawRepresentation: rawRepresentation) }
    }

    /// 16 bytes that name the key in every file sealed to it, so a file for an older key is known at once.
    public var keyID: Data {
        var input = Data()
        if let pqRawRepresentation {
            input.append(Data("pesto.inbox.key.v2".utf8))
            input.append(rawRepresentation)
            input.append(pqRawRepresentation)
        } else {
            input.append(Data("pesto.inbox.key.v1".utf8))
            input.append(rawRepresentation)
        }
        return Data(SHA256.hash(data: input).prefix(16))
    }

    public func serialized() -> Data {
        var out = Self.magic + Data([version]) + rawRepresentation
        if let pqRawRepresentation {
            out.append(pqRawRepresentation)
        }
        return out
    }

    public static func parse(_ data: Data) throws -> InboxPublicKey {
        let bytes = Data(data)
        let prefixLength = magic.count + 1
        guard bytes.count > prefixLength, bytes.prefix(magic.count) == magic else { throw InboxError.damaged }
        let version = bytes[magic.count]
        switch version {
        case v1Version:
            guard bytes.count == prefixLength + classicalKeyBytes else { throw InboxError.damaged }
            do {
                return try InboxPublicKey(rawRepresentation: Data(bytes.suffix(classicalKeyBytes)))
            } catch {
                throw InboxError.damaged
            }
        case v2Version:
            let expectedLength = prefixLength + classicalKeyBytes + PostQuantumSupport.xWingPublicKeyBytes
            guard bytes.count == expectedLength else { throw InboxError.damaged }
            let classical = Data(bytes[prefixLength..<(prefixLength + classicalKeyBytes)])
            let pq = Data(bytes.suffix(PostQuantumSupport.xWingPublicKeyBytes))
            do {
                return try InboxPublicKey(rawRepresentation: classical, pqRawRepresentation: pq)
            } catch {
                throw InboxError.damaged
            }
        default:
            throw InboxError.damaged
        }
    }
}
