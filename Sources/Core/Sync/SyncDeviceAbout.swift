// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation

/// `devices/<id>/about.pestoinfo` (ADR 0122): what a device says about itself, its kind and the devices it allowed,
/// sealed under the epoch's sync key and signed by the device. `PSTOINF1` carries Ed25519; `PSTOINF2` carries hybrid
/// Ed25519 + ML-DSA-65.
public struct SyncDeviceAbout: Codable, Equatable, Sendable {
    public struct Admission: Codable, Equatable, Sendable {
        public var deviceID: String
        public var byCode: Bool
        public var at: Date

        public init(deviceID: String, byCode: Bool, at: Date) {
            self.deviceID = deviceID
            self.byCode = byCode
            self.at = at
        }
    }

    public static let maxAdmissions = 64

    public var deviceID: String
    public var kind: String
    public var epoch: UInt32
    public var createdAt: Date
    public var admitted: [Admission]

    public init(deviceID: String, kind: String, epoch: UInt32, createdAt: Date, admitted: [Admission]) {
        self.deviceID = deviceID
        self.kind = kind
        self.epoch = epoch
        self.createdAt = createdAt
        self.admitted = Array(admitted.suffix(Self.maxAdmissions))
    }

    /// The same facts, whenever they were written: dates lose precision on disk.
    func says(sameAs other: SyncDeviceAbout) -> Bool {
        deviceID == other.deviceID && kind == other.kind && epoch == other.epoch
            && admitted.map(\.deviceID) == other.admitted.map(\.deviceID)
            && admitted.map(\.byCode) == other.admitted.map(\.byCode)
    }

    private var hasValidAdmissions: Bool {
        admitted.count <= Self.maxAdmissions && admitted.allSatisfy { SyncDeviceID.isValid($0.deviceID) }
    }

    private static let v1Magic = Data("PSTOINF1".utf8)
    private static let v2Magic = Data("PSTOINF2".utf8)
    private static let signatureLength = 64

    private static func signedBytes(_ payload: Data, vaultID: Data) -> Data {
        Data("pesto.sync.about.signature.v1".utf8) + vaultID + payload
    }

    private static func key(_ syncKey: SyncKey, vaultID: Data) -> SymmetricKey {
        syncKey.subkey(salt: vaultID, info: "pesto.sync.about.v1")
    }

    private static func associatedData(magic: Data, vaultID: Data, epoch: UInt32, deviceID: String) -> Data {
        var out = magic + vaultID
        out.appendBigEndian(epoch)
        out.append(Data(deviceID.utf8))
        return out
    }

    public func sealed(syncKey: SyncKey, vaultID: Data, signedBy device: SyncDeviceKeys) throws -> Data {
        try sealed(payload: SyncManifest.canonical(self), syncKey: syncKey, vaultID: vaultID, signedBy: device)
    }

    func sealed(payload: Data, syncKey: SyncKey, vaultID: Data, signedBy device: SyncDeviceKeys) throws -> Data {
        let sigs = try device.signHybrid(Self.signedBytes(payload, vaultID: vaultID), context: "about")
        let magic = sigs.pq == nil ? Self.v1Magic : Self.v2Magic
        var plaintext = sigs.classical
        if let pqSig = sigs.pq {
            plaintext.appendLengthPrefixed(pqSig)
        }
        plaintext.append(payload)
        let box = try AES.GCM.seal(
            plaintext,
            using: Self.key(syncKey, vaultID: vaultID),
            authenticating: Self.associatedData(magic: magic, vaultID: vaultID, epoch: epoch, deviceID: deviceID)
        )
        guard let combined = box.combined else { throw SyncError.malformed("device details") }
        return magic + combined
    }

    /// Opens only under the current epoch and only when the device whose verified record is `signer` signed it.
    public static func open(
        _ data: Data,
        syncKey: SyncKey,
        vaultID: Data,
        epoch: UInt32,
        signer: SyncDeviceRecord,
        enforcePostQuantum: Bool = PostQuantumSupport.isAvailable
    ) throws
        -> SyncDeviceAbout
    {
        guard data.count > v1Magic.count else { throw SyncError.malformed("device details") }
        let prefix = Data(data.prefix(v1Magic.count))
        let isV2: Bool
        switch prefix {
        case v2Magic: isV2 = true
        case v1Magic: isV2 = false
        default: throw SyncError.malformed("device details")
        }
        let plain: Data
        do {
            plain = try AES.GCM.open(
                AES.GCM.SealedBox(combined: Data(data.dropFirst(prefix.count))),
                using: key(syncKey, vaultID: vaultID),
                authenticating: associatedData(magic: prefix, vaultID: vaultID, epoch: epoch, deviceID: signer.deviceID)
            )
        } catch {
            throw SyncError.wrongKey
        }
        var reader = ByteReader(plain)
        let signature = try reader.bytes(signatureLength)
        let pqSig: Data?
        if isV2 {
            let pqLen = try Int(reader.u32())
            guard pqLen == PostQuantumSupport.mldsa65SignatureBytes else {
                throw SyncError.malformed("device details pq signature")
            }
            pqSig = try reader.bytes(pqLen)
        } else {
            pqSig = nil
        }
        let payloadOffset = signatureLength + (isV2 ? 4 + (pqSig?.count ?? 0) : 0)
        guard plain.count > payloadOffset else { throw SyncError.malformed("device details") }
        let payload = try reader.bytes(plain.count - payloadOffset)
        try signer.keys.verifyHybrid(
            classical: signature,
            pq: pqSig,
            over: signedBytes(payload, vaultID: vaultID),
            context: "about",
            enforcePostQuantum: enforcePostQuantum
        )
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        let about = try decoder.decode(SyncDeviceAbout.self, from: payload)
        guard about.deviceID == signer.deviceID, about.epoch == epoch,
              about.hasValidAdmissions else { throw SyncError.badSignature }
        return about
    }
}
