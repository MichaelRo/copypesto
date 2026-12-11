// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation

/// `devices/<id>/about.pestoinfo` (ADR 0122): what a device says about itself, its kind and the devices it allowed,
/// sealed under the epoch's sync key and signed by the device. A file of its own, so `SyncDeviceRecord` gains no field
/// an older reader would refuse; a reader opens it only with the keys of the device's verified record. The signature
/// covers the payload's exact bytes, so a later version may add a field without older readers refusing the file.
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

    private static let magic = Data("PSTOINF1".utf8)

    private static let signatureLength = 64

    private static func signedBytes(_ payload: Data, vaultID: Data) -> Data {
        Data("pesto.sync.about.signature.v1".utf8) + vaultID + payload
    }

    private static func key(_ syncKey: SyncKey, vaultID: Data) -> SymmetricKey {
        syncKey.subkey(salt: vaultID, info: "pesto.sync.about.v1")
    }

    private static func associatedData(vaultID: Data, epoch: UInt32, deviceID: String) -> Data {
        var out = magic + vaultID
        out.appendBigEndian(epoch)
        out.append(Data(deviceID.utf8))
        return out
    }

    public func sealed(syncKey: SyncKey, vaultID: Data, signedBy device: SyncDeviceKeys) throws -> Data {
        try sealed(payload: SyncManifest.canonical(self), syncKey: syncKey, vaultID: vaultID, signedBy: device)
    }

    func sealed(payload: Data, syncKey: SyncKey, vaultID: Data, signedBy device: SyncDeviceKeys) throws -> Data {
        let signature = try device.signing.signature(for: Self.signedBytes(payload, vaultID: vaultID))
        let box = try AES.GCM.seal(
            signature + payload, using: Self.key(syncKey, vaultID: vaultID),
            authenticating: Self.associatedData(vaultID: vaultID, epoch: epoch, deviceID: deviceID)
        )
        guard let combined = box.combined else { throw SyncError.malformed("device details") }
        return Self.magic + combined
    }

    /// Opens only under the current epoch and only when the device whose verified record is `signer` signed it.
    public static func open(
        _ data: Data, syncKey: SyncKey, vaultID: Data, epoch: UInt32, signer: SyncDeviceRecord
    ) throws
    -> SyncDeviceAbout {
        guard data.count > magic.count,
              data.prefix(magic.count) == magic else { throw SyncError.malformed("device details") }
        let plain: Data
        do {
            plain = try AES.GCM.open(
                AES.GCM.SealedBox(combined: Data(data.dropFirst(magic.count))), using: key(syncKey, vaultID: vaultID),
                authenticating: associatedData(vaultID: vaultID, epoch: epoch, deviceID: signer.deviceID)
            )
        } catch {
            throw SyncError.wrongKey
        }
        guard plain.count > signatureLength else { throw SyncError.malformed("device details") }
        let signature = Data(plain.prefix(signatureLength))
        let payload = Data(plain.dropFirst(signatureLength))
        let signed = signedBytes(payload, vaultID: vaultID)
        guard let key = try? signer.keys.signingKey(),
              key.isValidSignature(signature, for: signed) else { throw SyncError.badSignature }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .millisecondsSince1970
        let about = try decoder.decode(SyncDeviceAbout.self, from: payload)
        guard about.deviceID == signer.deviceID, about.epoch == epoch,
              about.hasValidAdmissions else { throw SyncError.badSignature }
        return about
    }
}
