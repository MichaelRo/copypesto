// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation

public enum PostQuantumError: Error, Equatable, Sendable {
    case unavailable
    case invalidKey
    case invalidSignature
}

/// Availability, exact wire sizes, and OS-26+ CryptoKit wrappers for X-Wing HPKE and ML-DSA-65 so `PestoCore`
/// continues to deploy to macOS 15 and iOS 18 (ADR 0107, ADR 0123).
public enum PostQuantumSupport: Sendable {
    public static let xWingPublicKeyBytes = 1216
    public static let xWingEncapsulatedKeyBytes = 1120
    public static let mldsa65PublicKeyBytes = 1952
    public static let mldsa65SignatureBytes = 3309

    public static var isAvailable: Bool {
        if #available(macOS 26.0, iOS 26.0, *) {
            return true
        }
        return false
    }

    public static func validateXWingPublicKey(_ raw: Data) throws {
        guard raw.count == xWingPublicKeyBytes else { throw PostQuantumError.invalidKey }
        guard #available(macOS 26.0, iOS 26.0, *) else { throw PostQuantumError.unavailable }
        _ = try XWingMLKEM768X25519.PublicKey(rawRepresentation: Data(raw))
    }

    public static func validateMLDSA65PublicKey(_ raw: Data) throws {
        guard raw.count == mldsa65PublicKeyBytes else { throw PostQuantumError.invalidKey }
        guard #available(macOS 26.0, iOS 26.0, *) else { throw PostQuantumError.unavailable }
        _ = try MLDSA65.PublicKey(rawRepresentation: Data(raw))
    }

    public static func verifyMLDSA65Signature(
        _ signature: Data, for data: Data, context: Data, publicKey: Data
    ) throws
        -> Bool
    {
        guard signature.count == mldsa65SignatureBytes, publicKey.count == mldsa65PublicKeyBytes else {
            return false
        }
        guard #available(macOS 26.0, iOS 26.0, *) else { throw PostQuantumError.unavailable }
        let key = try MLDSA65.PublicKey(rawRepresentation: Data(publicKey))
        return key.isValidSignature(Data(signature), for: Data(data), context: Data(context))
    }

    public static func sealXWingHPKE(
        _ plaintext: Data, to recipientPublicKey: Data, info: Data, authenticating aad: Data
    ) throws
        -> (encapsulatedKey: Data, ciphertext: Data)
    {
        guard recipientPublicKey.count == xWingPublicKeyBytes else { throw PostQuantumError.invalidKey }
        guard #available(macOS 26.0, iOS 26.0, *) else { throw PostQuantumError.unavailable }
        let recipient = try XWingMLKEM768X25519.PublicKey(rawRepresentation: Data(recipientPublicKey))
        var sender = try HPKE.Sender(
            recipientKey: recipient,
            ciphersuite: .XWingMLKEM768X25519_SHA256_AES_GCM_256,
            info: Data(info)
        )
        let sealed = try sender.seal(Data(plaintext), authenticating: Data(aad))
        let encapsulated = Data(sender.encapsulatedKey)
        guard encapsulated.count == xWingEncapsulatedKeyBytes else { throw PostQuantumError.invalidKey }
        return (encapsulated, Data(sealed))
    }

    public static func openXWingHPKE(
        encapsulatedKey: Data, ciphertext: Data, with privateKey: XWingPrivateKeyBox, info: Data,
        authenticating aad: Data
    ) throws
        -> Data
    {
        guard encapsulatedKey.count == xWingEncapsulatedKeyBytes else { throw PostQuantumError.invalidKey }
        guard #available(macOS 26.0, iOS 26.0, *) else { throw PostQuantumError.unavailable }
        let key = try privateKey.rawKey()
        var recipient = try HPKE.Recipient(
            privateKey: key,
            ciphersuite: .XWingMLKEM768X25519_SHA256_AES_GCM_256,
            info: Data(info),
            encapsulatedKey: Data(encapsulatedKey)
        )
        return try Data(recipient.open(Data(ciphertext), authenticating: Data(aad)))
    }
}
