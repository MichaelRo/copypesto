// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation

/// What Leave Sync writes into `left/<id>`: the leaving device's signature over the group, epoch and its id. The marker
/// is a file anyone with the folder can create, so Devices in This Sync drops a row only for a signed one (ADR 0017).
/// V1 is 64-byte Ed25519; v2 (`PSTOLFT2`) carries hybrid Ed25519 + ML-DSA-65.
public enum SyncDeparture {
    private static let v2Magic = Data("PSTOLFT2".utf8)

    private static func message(vaultID: Data, epoch: UInt32, deviceID: String) -> Data {
        var out = Data("pesto.sync.left.v1".utf8) + vaultID
        out.appendBigEndian(epoch)
        out.append(Data(deviceID.utf8))
        return out
    }

    public static func signed(
        vaultID: Data,
        epoch: UInt32,
        deviceID: String,
        by device: SyncDeviceKeys
    ) throws
        -> Data
    {
        let sigs = try device.signHybrid(
            message(vaultID: vaultID, epoch: epoch, deviceID: deviceID), context: "departure"
        )
        guard let pqSig = sigs.pq else { return sigs.classical }
        var out = v2Magic + sigs.classical
        out.appendLengthPrefixed(pqSig)
        return out
    }

    public static func verifies(
        _ marker: Data,
        vaultID: Data,
        epoch: UInt32,
        deviceID: String,
        keys: SyncDevicePublicKeys,
        enforcePostQuantum: Bool = PostQuantumSupport.isAvailable
    )
        -> Bool
    {
        let msg = message(vaultID: vaultID, epoch: epoch, deviceID: deviceID)
        if marker.prefix(v2Magic.count) == v2Magic {
            var reader = ByteReader(marker)
            guard (try? reader.bytes(v2Magic.count)) == v2Magic,
                  let classical = try? reader.bytes(64),
                  let len = try? Int(reader.u32()),
                  len == PostQuantumSupport.mldsa65SignatureBytes,
                  let pqSig = try? reader.bytes(len),
                  reader.isAtEnd else { return false }
            return (try? keys.verifyHybrid(
                classical: classical,
                pq: pqSig,
                over: msg,
                context: "departure",
                enforcePostQuantum: enforcePostQuantum
            )) != nil
        }
        return (try? keys.verifyHybrid(
            classical: marker,
            pq: nil,
            over: msg,
            context: "departure",
            enforcePostQuantum: enforcePostQuantum
        )) != nil
    }
}
