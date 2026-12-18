// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation

/// `devices/<id>/join.pestojoin`: a new Mac says it wants to join (interim mode, ADR 0018). It carries only public
/// keys,
/// signed by the new Mac, and it is readable by anyone with the folder; what protects the join is the words both
/// Macs show (`SyncPairingCode`), which a provider that swapped a key could not make match.
public struct SyncJoinRequest: Codable, Equatable, Sendable {
    public var deviceID: String
    public var name: String
    public var keys: SyncDevicePublicKeys
    public var vaultID: String
    /// The Mac this request is addressed to (the others ignore it), so only the Mac whose words the person compares
    /// can allow it.
    public var approverKeyID: String
    public var createdAt: Date
    /// Set only when the joiner scanned the approver's pairing code (ADR 0121); absent, the bytes are what they always
    /// were.
    public var pairingTag: String?
    public var signature: String = ""
    public var pqSignature: String?

    public init(
        deviceID: String, name: String, keys: SyncDevicePublicKeys, vaultID: Data, approverKeyID: String = "",
        createdAt: Date
    ) {
        self.deviceID = deviceID
        self.approverKeyID = approverKeyID
        self.name = name
        self.keys = keys
        self.vaultID = vaultID.hexString
        self.createdAt = createdAt
    }

    private func signingBytes() throws -> Data {
        var unsigned = self
        unsigned.signature = ""
        unsigned.pqSignature = nil
        return try SyncManifest.canonical(unsigned)
    }

    public func signed(by device: SyncDeviceKeys) throws -> SyncJoinRequest {
        var copy = self
        let sigs = try device.signHybrid(signingBytes(), context: "join-request")
        copy.signature = sigs.classical.base64EncodedString()
        copy.pqSignature = sigs.pq?.base64EncodedString()
        return copy
    }

    public func serialized() throws -> Data {
        try SyncManifest.canonical(self)
    }

    public static func parse(_ data: Data, enforcePostQuantum: Bool = PostQuantumSupport.isAvailable) throws
        -> SyncJoinRequest
    {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        let request = try decoder.decode(SyncJoinRequest.self, from: data)
        guard request.pairingTag?.isEmpty != true else { throw SyncError.malformed("pairing tag") }
        guard SyncDeviceID.isValid(request.deviceID) else { throw SyncError.malformed("device id") }
        try request.keys.validatePostQuantumKeys()
        guard let signature = Data(base64Encoded: request.signature) else { throw SyncError.badSignature }
        let pqSig: Data?
        if let encodedPQ = request.pqSignature {
            guard let decoded = Data(base64Encoded: encodedPQ) else { throw SyncError.badSignature }
            pqSig = decoded
        } else {
            pqSig = nil
        }
        try request.keys.verifyHybrid(
            classical: signature,
            pq: pqSig,
            over: request.signingBytes(),
            context: "join-request",
            enforcePostQuantum: enforcePostQuantum
        )
        return request
    }

    /// The words the approving Mac and the joining Mac must see the same.
    public func pairingWords(approver: SyncDevicePublicKeys) -> [String] {
        let vault = Data(hexString: vaultID) ?? Data()
        return SyncPairingCode.words(
            vaultID: vault, keyA: keys.pairingKeyMaterial, keyB: approver.pairingKeyMaterial
        )
    }
}

/// `devices/<approver>/grants/<new id>.pestogrant`: the sync key, sealed to the joining device's key with HPKE (v1
/// X25519 or v2 X-Wing), and signed by the approving device. Only the joining device can open it.
public struct SyncGrant: Codable, Equatable, Sendable {
    public var version: Int?
    public var vaultID: String
    public var epoch: UInt32
    public var forDeviceID: String
    public var approver: SyncDevicePublicKeys
    public var encapsulatedKey: Data
    public var sealedKey: Data
    /// Set only when the approver scanned the joiner's pairing code (ADR 0121).
    public var pairingTag: String?
    public var signature: String = ""
    public var pqSignature: String?

    private static let v1Suite = HPKE.Ciphersuite.Curve25519_SHA256_ChachaPoly

    private static func context(version: Int, vaultID: Data, epoch: UInt32, deviceID: String) -> Data {
        let tag = version == 2 ? "pesto.sync.grant.v2" : "pesto.sync.grant.v1"
        var out = Data(tag.utf8) + vaultID
        out.appendBigEndian(epoch)
        out.append(Data(deviceID.utf8))
        return out
    }

    private func signingBytes() throws -> Data {
        var unsigned = self
        unsigned.signature = ""
        unsigned.pqSignature = nil
        return try SyncManifest.canonical(unsigned)
    }

    public static func seal(
        key: SyncKey, vaultID: Data, epoch: UInt32, to request: SyncJoinRequest, approver: SyncDeviceKeys,
        pairing offer: SyncPairingOffer? = nil
    ) throws
        -> SyncGrant
    {
        var grant: SyncGrant
        if approver.hasPostQuantumAgreement,
           let pqRecipient = request.keys.pqAgreement,
           PostQuantumSupport.isAvailable
        {
            let context = Self.context(version: 2, vaultID: vaultID, epoch: epoch, deviceID: request.deviceID)
            let sealed = try PostQuantumSupport.sealXWingHPKE(
                key.data, to: pqRecipient, info: context, authenticating: context
            )
            grant = SyncGrant(
                version: 2,
                vaultID: vaultID.hexString,
                epoch: epoch,
                forDeviceID: request.deviceID,
                approver: approver.publicKeys,
                encapsulatedKey: sealed.encapsulatedKey,
                sealedKey: sealed.ciphertext
            )
        } else {
            let recipient = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: request.keys.agreement)
            let context = Self.context(version: 1, vaultID: vaultID, epoch: epoch, deviceID: request.deviceID)
            var sender = try HPKE.Sender(recipientKey: recipient, ciphersuite: v1Suite, info: context)
            let sealed = try sender.seal(key.data, authenticating: context)
            grant = SyncGrant(
                version: nil,
                vaultID: vaultID.hexString,
                epoch: epoch,
                forDeviceID: request.deviceID,
                approver: approver.publicKeys,
                encapsulatedKey: Data(sender.encapsulatedKey),
                sealedKey: Data(sealed)
            )
        }
        if let offer { grant.pairingTag = SyncPairingTag.forGrant(grant, joiner: request.keys, offer: offer) }
        return try grant.signed(by: approver)
    }

    private func signed(by approver: SyncDeviceKeys) throws -> SyncGrant {
        var copy = self
        let sigs = try approver.signHybrid(copy.signingBytes(), context: "grant")
        copy.signature = sigs.classical.base64EncodedString()
        copy.pqSignature = sigs.pq?.base64EncodedString()
        return copy
    }

    func resignedForTesting(by approver: SyncDeviceKeys) throws -> SyncGrant {
        try signed(by: approver)
    }

    public func serialized() throws -> Data {
        try SyncManifest.canonical(self)
    }

    public static func parse(_ data: Data) throws -> SyncGrant {
        let grant = try JSONDecoder().decode(SyncGrant.self, from: data)
        guard grant.pairingTag?.isEmpty != true else { throw SyncError.malformed("pairing tag") }
        guard SyncDeviceID.isValid(grant.forDeviceID) else { throw SyncError.malformed("device id") }
        try grant.approver.validatePostQuantumKeys()
        return grant
    }

    /// The words the joining Mac shows for this grant, to be compared with the approving Mac's screen.
    public func pairingWords(for request: SyncJoinRequest) -> [String] {
        request.pairingWords(approver: approver)
    }

    /// Checks that this grant carries a valid signature from `deviceID` in `trust` (without needing to open the sealed
    /// sync key).
    public func verifySignature(
        against trust: SyncTrust,
        deviceID: String,
        enforcePostQuantum: Bool = PostQuantumSupport.isAvailable
    )
    -> Bool {
        guard let sig = Data(base64Encoded: signature) else { return false }
        let pqSig: Data?
        if let encodedPQ = pqSignature {
            guard let decoded = Data(base64Encoded: encodedPQ) else { return false }
            pqSig = decoded
        } else {
            pqSig = nil
        }
        do {
            try trust.verify(
                sig,
                pqSignature: pqSig,
                over: signingBytes(),
                context: "grant",
                signerID: approver.keyID,
                deviceID: deviceID,
                enforcePostQuantum: enforcePostQuantum
            )
            return true
        } catch {
            return false
        }
    }

    /// Opens a grant addressed to this Mac, once the person has confirmed the words: `expectedApprover` is the
    /// approver those words named. A grant signed by anyone else, for another Mac, vault or epoch, or changed, or
    /// downgraded when both sides support X-Wing, does not open.
    public func open(
        device: SyncDeviceKeys,
        deviceID: String,
        vaultID: Data,
        expectedApprover: SyncDevicePublicKeys,
        enforcePostQuantum: Bool = PostQuantumSupport.isAvailable
    ) throws
        -> (key: SyncKey, epoch: UInt32)
    {
        guard self.vaultID == vaultID.hexString else { throw SyncError.wrongVault }
        guard forDeviceID == deviceID else { throw SyncError.deviceUnknown }
        guard approver == expectedApprover, let signature = Data(base64Encoded: signature) else {
            throw SyncError.badSignature
        }
        let pqSig: Data?
        if let encodedPQ = pqSignature {
            guard let decoded = Data(base64Encoded: encodedPQ) else { throw SyncError.badSignature }
            pqSig = decoded
        } else {
            pqSig = nil
        }
        try expectedApprover.verifyHybrid(
            classical: signature,
            pq: pqSig,
            over: signingBytes(),
            context: "grant",
            enforcePostQuantum: enforcePostQuantum
        )
        let effectiveVersion = version ?? 1
        switch effectiveVersion {
        case 2:
            guard let pqPrivateKey = device.pqAgreement else { throw SyncError.unsupportedVersion }
            let context = Self.context(version: 2, vaultID: vaultID, epoch: epoch, deviceID: deviceID)
            do {
                let plain = try PostQuantumSupport.openXWingHPKE(
                    encapsulatedKey: encapsulatedKey,
                    ciphertext: sealedKey,
                    with: pqPrivateKey,
                    info: context,
                    authenticating: context
                )
                return try (SyncKey(data: plain), epoch)
            } catch {
                throw SyncError.wrongKey
            }
        case 1:
            if enforcePostQuantum, device.hasPostQuantumAgreement, expectedApprover.pqAgreement != nil {
                throw SyncError.downgradeRefused
            }
            let context = Self.context(version: 1, vaultID: vaultID, epoch: epoch, deviceID: deviceID)
            do {
                var recipient = try HPKE.Recipient(
                    privateKey: device.agreement,
                    ciphersuite: Self.v1Suite,
                    info: context,
                    encapsulatedKey: encapsulatedKey
                )
                return try (SyncKey(data: recipient.open(sealedKey, authenticating: context)), epoch)
            } catch {
                throw SyncError.wrongKey
            }
        default:
            throw SyncError.unsupportedVersion
        }
    }
}

extension Data {
    init?(hexString: String) {
        guard hexString.count.isMultiple(of: 2) else { return nil }
        var bytes: [UInt8] = []
        var index = hexString.startIndex
        while index < hexString.endIndex {
            let next = hexString.index(index, offsetBy: 2)
            guard let byte = UInt8(hexString[index..<next], radix: 16) else { return nil }
            bytes.append(byte)
            index = next
        }
        self.init(bytes)
    }
}
