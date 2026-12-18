// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation

/// The proof that an artifact in the folder was written by the device that scanned (or showed) a pairing code (ADR
/// 0017). One tag per direction: the joiner tags its request when it scanned the approver's code, and the approver
/// tags its grant when it scanned the joiner's code. The key comes from the offer's secret and is bound to that one
/// offer; the transcript binds the vault, the joiner's device id and both devices' public keys, so a provider that
/// swaps a key, moves a file or replays an older tag fails the check.
public enum SyncPairingTag {
    public static func fingerprint(of keys: SyncDevicePublicKeys) -> Data {
        var hash = SHA256()
        if keys.pqSigning == nil, keys.pqAgreement == nil {
            hash.update(data: Data("pesto.sync.pair-code.keys.v1".utf8))
            hash.update(data: keys.signing)
            hash.update(data: keys.agreement)
        } else {
            hash.update(data: Data("pesto.sync.pair-code.keys.v2".utf8))
            var encoded = Data()
            encoded.appendKeys(keys)
            hash.update(data: encoded)
        }
        return Data(hash.finalize())
    }

    /// Constant time, so a comparison does not say how many leading bytes matched.
    public static func fingerprint(of keys: SyncDevicePublicKeys, matches expected: Data) -> Bool {
        let actual = fingerprint(of: keys)
        guard actual.count == expected.count else { return false }
        return zip(actual, expected).reduce(UInt8(0)) { $0 | ($1.0 ^ $1.1) } == 0
    }

    static func forRequest(
        _ request: SyncJoinRequest, approver: SyncDevicePublicKeys, offer: SyncPairingOffer
    )
    -> String {
        Data(HMAC<SHA256>.authenticationCode(
            for: requestTranscript(request, approver: approver, vaultID: offer.vaultID), using: key(offer)
        )).base64EncodedString()
    }

    public static func verifies(
        _ request: SyncJoinRequest, approver: SyncDevicePublicKeys, offer: SyncPairingOffer
    )
    -> Bool {
        guard let text = request.pairingTag, let tag = Data(base64Encoded: text), tag.count == 32,
              Data(hexString: request.vaultID) == offer.vaultID else { return false }
        return HMAC<SHA256>.isValidAuthenticationCode(
            tag, authenticating: requestTranscript(request, approver: approver, vaultID: offer.vaultID),
            using: key(offer)
        )
    }

    static func forGrant(_ grant: SyncGrant, joiner: SyncDevicePublicKeys, offer: SyncPairingOffer) -> String {
        Data(HMAC<SHA256>.authenticationCode(
            for: grantTranscript(grant, joiner: joiner, vaultID: offer.vaultID), using: key(offer)
        )).base64EncodedString()
    }

    public static func verifies(_ grant: SyncGrant, joiner: SyncDevicePublicKeys, offer: SyncPairingOffer) -> Bool {
        guard let text = grant.pairingTag, let tag = Data(base64Encoded: text), tag.count == 32,
              Data(hexString: grant.vaultID) == offer.vaultID else { return false }
        return HMAC<SHA256>.isValidAuthenticationCode(
            tag, authenticating: grantTranscript(grant, joiner: joiner, vaultID: offer.vaultID), using: key(offer)
        )
    }

    private static func key(_ offer: SyncPairingOffer) -> SymmetricKey {
        var info = Data("pesto.sync.pair-code.v1".utf8)
        info.append(offer.role.rawValue)
        info.append(offer.vaultID)
        info.appendLengthPrefixed(Data(offer.deviceID.utf8))
        info.appendBigEndian(UInt32(clamping: Int(offer.expiresAt.timeIntervalSince1970)))
        return HKDF<SHA256>.deriveKey(
            inputKeyMaterial: SymmetricKey(data: offer.secret), salt: Data("pesto.sync.pair-code.salt.v1".utf8),
            info: info, outputByteCount: 32
        )
    }

    /// Every variable-length field is length-prefixed; the vault is the offer's own, which `verifies` has matched
    /// against the artifact's, so a vault id that does not decode fails closed.
    private static func requestTranscript(
        _ request: SyncJoinRequest, approver: SyncDevicePublicKeys, vaultID: Data
    )
    -> Data {
        var out = Data("req".utf8)
        out.appendLengthPrefixed(vaultID)
        out.appendLengthPrefixed(Data(request.deviceID.utf8))
        out.appendKeys(request.keys)
        out.appendKeys(approver)
        return out
    }

    private static func grantTranscript(_ grant: SyncGrant, joiner: SyncDevicePublicKeys, vaultID: Data) -> Data {
        var out = Data("grant".utf8)
        out.appendLengthPrefixed(vaultID)
        out.appendLengthPrefixed(Data(grant.forDeviceID.utf8))
        out.appendKeys(joiner)
        out.appendKeys(grant.approver)
        out.appendBigEndian(grant.epoch)
        out.append(Data(SHA256.hash(data: grant.encapsulatedKey + grant.sealedKey)))
        return out
    }
}

extension Data {
    mutating func appendLengthPrefixed(_ bytes: Data) {
        appendBigEndian(UInt32(bytes.count))
        append(bytes)
    }

    fileprivate mutating func appendKeys(_ keys: SyncDevicePublicKeys) {
        appendLengthPrefixed(keys.signing)
        appendLengthPrefixed(keys.agreement)
        if keys.pqSigning != nil || keys.pqAgreement != nil {
            appendLengthPrefixed(keys.pqSigning ?? Data())
            appendLengthPrefixed(keys.pqAgreement ?? Data())
        }
    }
}
