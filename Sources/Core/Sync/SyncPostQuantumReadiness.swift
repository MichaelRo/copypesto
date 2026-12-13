// SPDX-License-Identifier: MIT
import Foundation

/// Whether an active sync group is still on pre-post-quantum cryptography and ready to rotate to a new epoch
/// (ADR 0123).
public enum SyncPostQuantumReadiness: Equatable, Sendable {
    case notApplicable
    case upToDate
    case waitingForPeers(count: Int)
    case readyToRotate(epoch: UInt32)

    public static func evaluate(
        group: SyncGroup,
        layout: SyncFolderLayout,
        postQuantumAvailable: Bool = PostQuantumSupport.isAvailable
    )
    -> SyncPostQuantumReadiness {
        guard postQuantumAvailable else { return .notApplicable }
        let vaultIsPQ = group.vault.creator.pqSigning != nil && group.vault.creator.pqAgreement != nil
        let hasActiveEpochV1Grant = containsActiveEpochV1Grant(group: group, layout: layout)
        guard !vaultIsPQ || hasActiveEpochV1Grant else { return .upToDate }

        let missingPeers = group.devices.count { record in
            record.keys.pqSigning == nil || record.keys.pqAgreement == nil
        }
        if missingPeers > 0 {
            return .waitingForPeers(count: missingPeers)
        }
        guard !group.devices.isEmpty else { return .notApplicable }
        return .readyToRotate(epoch: group.epoch)
    }

    private static func containsActiveEpochV1Grant(group: SyncGroup, layout: SyncFolderLayout) -> Bool {
        let expectedVaultHex = group.vault.vaultID.hexString
        let trust = group.trust
        let leftIDs = layout.leftDeviceIDs()
        let fm = FileManager.default
        for record in group.devices where !leftIDs.contains(record.deviceID) {
            let grantsDir = layout.grants(record.deviceID)
            guard let names = try? fm.contentsOfDirectory(atPath: grantsDir.path) else { continue }
            for name in names where name.hasSuffix(".pestogrant") && !name.hasPrefix(".") {
                let url = grantsDir.appendingPathComponent(name)
                guard let data = SyncSmallFile.read(url),
                      let grant = try? SyncGrant.parse(data) else { continue }
                if grant.epoch == group.epoch,
                   (grant.version ?? 1) == 1,
                   grant.vaultID == expectedVaultHex,
                   grant.verifySignature(against: trust, deviceID: record.deviceID, enforcePostQuantum: false)
                {
                    return true
                }
            }
        }
        return false
    }
}
