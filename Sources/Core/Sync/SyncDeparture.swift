// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation

/// What Leave Sync writes into `left/<id>`: the leaving device's signature over the group, epoch and its id. The marker
/// is a file anyone with the folder can create, so Devices in This Sync drops a row only for a signed one (ADR 0122).
public enum SyncDeparture {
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
    -> Data {
        try device.signing.signature(for: message(vaultID: vaultID, epoch: epoch, deviceID: deviceID))
    }

    public static func verifies(
        _ marker: Data, vaultID: Data, epoch: UInt32, deviceID: String, keys: SyncDevicePublicKeys
    )
    -> Bool {
        guard let key = try? keys.signingKey() else { return false }
        return key.isValidSignature(marker, for: message(vaultID: vaultID, epoch: epoch, deviceID: deviceID))
    }
}
