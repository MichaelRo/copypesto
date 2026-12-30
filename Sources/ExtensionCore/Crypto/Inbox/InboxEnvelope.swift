// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation

/// One inbox file: `PESTOINB`, a version byte, the recipient key's id (16 bytes) and HPKE's encapsulated key
/// (32 bytes for v1 X25519, or 1,120 bytes for v2 X-Wing), then the item sealed with HPKE to the app's inbox key.
/// The whole header is the associated data, so a changed byte anywhere does not open.
public enum InboxEnvelope {
    public static let magic = Data("PESTOINB".utf8)
    public static let v1Version: UInt8 = 1
    public static let v2Version: UInt8 = 2
    public static let v1Suite = HPKE.Ciphersuite.Curve25519_SHA256_ChachaPoly
    public static let v1Info = Data("pesto.inbox.v1".utf8)
    public static let v2Info = Data("pesto.inbox.v2".utf8)
    public static let keyIDBytes = 16
    public static let v1EncapsulatedBytes = 32
    public static var v1HeaderLength: Int {
        magic.count + 1 + keyIDBytes + v1EncapsulatedBytes
    }

    public static var v2HeaderLength: Int {
        magic.count + 1 + keyIDBytes + PostQuantumSupport.xWingEncapsulatedKeyBytes
    }

    public static func seal(
        _ item: InboxItem, to key: InboxPublicKey, allowPostQuantum: Bool = PostQuantumSupport.isAvailable
    ) throws
        -> Data
    {
        let plaintext = try item.validated().plaintext()
        if allowPostQuantum, let pqKey = key.pqRawRepresentation {
            guard #available(macOS 26.0, iOS 26.0, *) else { throw InboxError.unsupportedVersion }
            let recipient = try XWingMLKEM768X25519.PublicKey(rawRepresentation: Data(pqKey))
            var sender = try HPKE.Sender(
                recipientKey: recipient,
                ciphersuite: .XWingMLKEM768X25519_SHA256_AES_GCM_256,
                info: v2Info
            )
            let encapsulated = Data(sender.encapsulatedKey)
            guard encapsulated.count == PostQuantumSupport.xWingEncapsulatedKeyBytes else { throw InboxError.damaged }
            let header = magic + Data([v2Version]) + key.keyID + encapsulated
            return try header + Data(sender.seal(plaintext, authenticating: header))
        }
        var sender = try HPKE.Sender(recipientKey: key.agreementKey, ciphersuite: v1Suite, info: v1Info)
        let encapsulated = Data(sender.encapsulatedKey)
        guard encapsulated.count == v1EncapsulatedBytes else { throw InboxError.damaged }
        let classicalKeyID = try InboxPublicKey(key.agreementKey).keyID
        let header = magic + Data([v1Version]) + classicalKeyID + encapsulated
        return try header + Data(sender.seal(plaintext, authenticating: header))
    }
}
