// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation

public extension PostQuantumSupport {
    static func openXWingHPKE(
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
