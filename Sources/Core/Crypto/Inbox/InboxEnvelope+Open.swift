// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation

public extension InboxPublicKey {
    init(_ pair: InboxPrivateKeyPair) {
        self.init(
            trustedRawRepresentation: Data(pair.classical.publicKey.rawRepresentation),
            pqRawRepresentation: pair.postQuantum?.publicKeyBytes
        )
    }
}

public extension InboxEnvelope {
    static func open(_ data: Data, with privateKey: Curve25519.KeyAgreement.PrivateKey) throws -> InboxItem {
        try open(data, with: InboxPrivateKeyPair(classical: privateKey, postQuantum: nil))
    }

    static func open(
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
