// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation

/// One inbox file: `PESTOINB`, a version byte, the recipient key's id (16 bytes) and HPKE's encapsulated key
/// (32 bytes for v1 X25519, or 1,120 bytes for v2 X-Wing), then the item sealed with HPKE to the app's inbox key.
/// The whole header is the associated data, so a changed byte anywhere does not open.
public enum InboxEnvelope {
    private static let magic = Data("PESTOINB".utf8)
    private static let v1Version: UInt8 = 1
    private static let v2Version: UInt8 = 2
    private static let v1Suite = HPKE.Ciphersuite.Curve25519_SHA256_ChachaPoly
    private static let v1Info = Data("pesto.inbox.v1".utf8)
    private static let v2Info = Data("pesto.inbox.v2".utf8)
    private static let keyIDBytes = 16
    private static let v1EncapsulatedBytes = 32
    private static var v1HeaderLength: Int {
        magic.count + 1 + keyIDBytes + v1EncapsulatedBytes
    }

    private static var v2HeaderLength: Int {
        magic.count + 1 + keyIDBytes + PostQuantumSupport.xWingEncapsulatedKeyBytes
    }

    public static func seal(
        _ item: InboxItem, to key: InboxPublicKey, allowPostQuantum: Bool = PostQuantumSupport.isAvailable
    ) throws
        -> Data
    {
        let plaintext = try item.validated().plaintext()
        if allowPostQuantum, let pqKey = key.pqRawRepresentation {
            // Two-step seal: header carries encapsulatedKey and is also the HPKE AAD.
            // Wait — HPKE.Sender generates encapsulatedKey at init time, so PostQuantumSupport.sealXWingHPKE
            // needs the header as AAD, OR we use a helper that exposes encapsulatedKey before seal.
            // Let's seal directly on OS 26+ or pass a header builder!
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
        let header = magic + Data([v1Version]) + key.keyID + encapsulated
        return try header + Data(sender.seal(plaintext, authenticating: header))
    }

    public static func open(_ data: Data, with privateKey: Curve25519.KeyAgreement.PrivateKey) throws -> InboxItem {
        try open(data, with: InboxPrivateKeyPair(classical: privateKey, postQuantum: nil))
    }

    public static func open(
        _ data: Data, with pair: InboxPrivateKeyPair, refuseClassicalDowngrade: Bool = false
    ) throws
        -> InboxItem
    {
        let bytes = Data(data)
        guard bytes.count > magic.count + 1, bytes.prefix(magic.count) == magic else {
            throw InboxError.damaged
        }
        let version = bytes[magic.count]
        switch version {
        case v2Version:
            guard bytes.count > v2HeaderLength + 16 else { throw InboxError.damaged }
            guard let pqPrivateKey = pair.postQuantum else { throw InboxError.unsupportedVersion }
            let header = Data(bytes.prefix(v2HeaderLength))
            let keyID = Data(bytes.subdata(in: (magic.count + 1)..<(magic.count + 1 + keyIDBytes)))
            guard keyID == InboxPublicKey(pair).keyID else { throw InboxError.wrongKey }
            let encapsulated = Data(bytes.subdata(in: (magic.count + 1 + keyIDBytes)..<v2HeaderLength))
            let ciphertext = Data(bytes.subdata(in: v2HeaderLength..<bytes.count))
            let plaintext: Data
            do {
                plaintext = try PostQuantumSupport.openXWingHPKE(
                    encapsulatedKey: encapsulated,
                    ciphertext: ciphertext,
                    with: pqPrivateKey,
                    info: v2Info,
                    authenticating: header
                )
            } catch {
                throw InboxError.wrongKey
            }
            return try InboxItem.parse(plaintext: plaintext).validated()
        case v1Version:
            if refuseClassicalDowngrade, pair.postQuantum != nil {
                throw InboxError.downgradeRefused
            }
            guard bytes.count > v1HeaderLength + 16 else { throw InboxError.damaged }
            let header = Data(bytes.prefix(v1HeaderLength))
            let keyID = Data(bytes.subdata(in: (magic.count + 1)..<(magic.count + 1 + keyIDBytes)))
            guard keyID == InboxPublicKey(pair.classical.publicKey).keyID else { throw InboxError.wrongKey }
            let encapsulated = Data(bytes.subdata(in: (magic.count + 1 + keyIDBytes)..<v1HeaderLength))
            let plaintext: Data
            do {
                var recipient = try HPKE.Recipient(
                    privateKey: pair.classical, ciphersuite: v1Suite, info: v1Info, encapsulatedKey: encapsulated
                )
                plaintext = try recipient.open(
                    Data(bytes.subdata(in: v1HeaderLength..<bytes.count)), authenticating: header
                )
            } catch {
                throw InboxError.wrongKey
            }
            return try InboxItem.parse(plaintext: plaintext).validated()
        default:
            throw InboxError.damaged
        }
    }
}
