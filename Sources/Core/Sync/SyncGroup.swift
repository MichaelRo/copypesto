// SPDX-License-Identifier: MIT
import Foundation

/// A sync group as one Mac sees it once it holds the key: the current vault, the key, and the devices whose records
/// open under that key (the signatures this Mac trusts).
public struct SyncGroup: Sendable {
    public let vault: SyncVault
    public let key: SyncKey
    public let devices: [SyncDeviceRecord]

    /// The vault's creator is trusted whether or not its device record is still in the folder: a Mac that made the
    /// group and then left (Leave Sync removes its record) must not take the group away from the others.
    public var trust: SyncTrust {
        trust(pinnedKeys: [:])
    }

    public func trust(pinnedKeys: [String: SyncDevicePublicKeys]) -> SyncTrust {
        let effectiveRecords = devices.map { record -> (deviceID: String, keys: SyncDevicePublicKeys) in
            let keys = pinnedKeys[record.deviceID].map { record.keys.enforcingPostQuantumPin(from: $0) } ?? record.keys
            return (record.deviceID, keys)
        }
        return SyncTrust(
            effectiveRecords.map(\.keys) + [vault.creator],
            devices: Dictionary(
                effectiveRecords.map { ($0.deviceID, $0.keys.keyID) },
                uniquingKeysWith: { first, _ in first }
            )
        )
    }

    public var epoch: UInt32 {
        vault.epoch
    }
}

public enum SyncGroupOpening: Sendable {
    /// No sync group in the folder.
    case empty
    /// A group is there, but this Mac does not have its key (iCloud Keychain off, or a new Mac in the interim mode).
    case needsKey(SyncVault)
    case ready(SyncGroup)
}

/// Who this Mac is in the group: its id, a name people recognize, and its keys.
public struct SyncIdentity: Sendable {
    public var deviceID: String
    public var name: String
    public var keys: SyncDeviceKeys

    public init(deviceID: String, name: String, keys: SyncDeviceKeys) {
        self.deviceID = deviceID
        self.name = name
        self.keys = keys
    }
}

public enum SyncGroupManager {
    /// Maximum consecutive epoch collisions skipped when another device already wrote the next epoch key into iCloud
    /// Keychain before iCloud Drive delivered its vault file.
    public static let maxEpochAdvance: UInt32 = 32

    private struct EpochStart {
        let epoch: UInt32
        let vaultID: Data?
        let allowAdvance: Bool
    }

    /// Makes a new sync group in an empty folder: the vault, a new key (kept in `keyStore`), this Mac's device record.
    /// Returns the recovery key, which is the sync key itself.
    public static func create(
        layout: SyncFolderLayout, identity: SyncIdentity, keyStore: any SyncKeyStoring, now: Date = .now
    ) throws
    -> (group: SyncGroup, recoveryKey: String) {
        try startEpoch(
            layout: layout, start: EpochStart(epoch: 1, vaultID: nil, allowAdvance: false), identity: identity,
            keyStore: keyStore, now: now
        )
    }

    /// Starts a new epoch with a new key (Reset Sync). The others find the new vault file and switch. If another device
    /// already claimed `group.epoch + 1` in iCloud Keychain before its vault file arrived via iCloud Drive, advances
    /// monotonically to the next free epoch without overwriting any existing key.
    public static func reset(
        layout: SyncFolderLayout, from group: SyncGroup, identity: SyncIdentity, keyStore: any SyncKeyStoring,
        now: Date = .now
    ) throws
    -> (group: SyncGroup, recoveryKey: String) {
        let (nextEpoch, overflow) = group.epoch.addingReportingOverflow(1)
        guard !overflow else { throw SyncKeyStoreError.conflict }
        return try startEpoch(
            layout: layout, start: EpochStart(epoch: nextEpoch, vaultID: group.vault.vaultID, allowAdvance: true),
            identity: identity, keyStore: keyStore, now: now
        )
    }

    /// Starts a new epoch when this device sees a group vault (`needsKey`) without holding its current key.
    public static func forceResetWithoutKey(
        layout: SyncFolderLayout, from vault: SyncVault, identity: SyncIdentity, keyStore: any SyncKeyStoring,
        now: Date = .now
    ) throws
    -> (group: SyncGroup, recoveryKey: String) {
        let (nextEpoch, overflow) = vault.epoch.addingReportingOverflow(1)
        guard !overflow else { throw SyncKeyStoreError.conflict }
        return try startEpoch(
            layout: layout, start: EpochStart(epoch: nextEpoch, vaultID: vault.vaultID, allowAdvance: true),
            identity: identity, keyStore: keyStore, now: now
        )
    }

    private static func startEpoch(
        layout: SyncFolderLayout, start: EpochStart, identity: SyncIdentity,
        keyStore: any SyncKeyStoring,
        now: Date
    ) throws
    -> (group: SyncGroup, recoveryKey: String) {
        let baseEpoch = start.epoch
        let vaultID = start.vaultID
        let allowEpochAdvance = start.allowAdvance
        let device = identity.keys
        try FileManager.default.createDirectory(at: layout.root, withIntermediateDirectories: true)
        let attempts: UInt32 = allowEpochAdvance ? maxEpochAdvance : 1
        var claimed: (vault: SyncVault, key: SyncKey)?
        for offset in 0..<attempts {
            let (candidateEpoch, overflow) = baseEpoch.addingReportingOverflow(offset)
            guard !overflow else { throw SyncKeyStoreError.conflict }
            let key = SyncKey.generate()
            let vault = vaultID
                .map { SyncVault.create(vaultID: $0, epoch: candidateEpoch, syncKey: key, creator: device) }
                ?? SyncVault.create(epoch: candidateEpoch, syncKey: key, creator: device)
            do {
                try keyStore.saveSyncKey(key, vaultID: vault.vaultID, epoch: candidateEpoch)
                claimed = (vault, key)
                break
            } catch SyncKeyStoreError.conflict where allowEpochAdvance {
                continue
            }
        }
        guard let claimed else { throw SyncKeyStoreError.conflict }
        if baseEpoch > 1 {
            // Remove this device's own old-epoch grants only after the new epoch key is safely claimed.
            try? FileManager.default.removeItem(at: layout.grants(identity.deviceID))
        }
        let record = try writeDeviceRecord(
            layout: layout, vault: claimed.vault, key: claimed.key, identity: identity, now: now
        )
        try claimed.vault.serialized(signedBy: device).write(
            to: layout.vault(epoch: claimed.vault.epoch), options: .atomic
        )
        return (SyncGroup(vault: claimed.vault, key: claimed.key, devices: [record]), claimed.key.recoveryKey)
    }

    /// Writes this Mac's device record under the group's key, which is how a Mac that has the key joins (and how every
    /// Mac re-announces itself in a new epoch).
    @discardableResult
    public static func writeDeviceRecord(
        layout: SyncFolderLayout, vault: SyncVault, key: SyncKey, identity: SyncIdentity, now: Date = .now
    ) throws
    -> SyncDeviceRecord {
        let record = SyncDeviceRecord(
            deviceID: identity.deviceID, name: identity.name, keys: identity.keys.publicKeys, epoch: vault.epoch,
            createdAt: now
        )
        try FileManager.default.createDirectory(at: layout.device(identity.deviceID), withIntermediateDirectories: true)
        try record.sealed(syncKey: key, vaultID: vault.vaultID, signedBy: identity.keys)
            .write(to: layout.deviceRecord(identity.deviceID), options: .atomic)
        try SyncPublicIdentity(deviceID: identity.deviceID, name: identity.name, keys: identity.keys.publicKeys)
            .serialized(signedBy: identity.keys).write(to: layout.identity(identity.deviceID), options: .atomic)
        return record
    }

    /// Finds the group a folder holds: the newest epoch whose vault file is validly signed by its creator and opens
    /// with a key this Mac has, and the key for it if this Mac has one. Two vaults of the same epoch (two resets that
    /// raced) resolve to the one
    /// with the smaller file hash, the same on every Mac.
    public static func open(
        layout: SyncFolderLayout, keyStore: any SyncKeyStoring, preferring joined: Data? = nil
    ) throws
    -> SyncGroupOpening {
        let ordered = vaults(layout: layout, preferring: joined)
        guard let newest = ordered.first else { return .empty }
        for candidate in ordered {
            guard let key = try keyStore.syncKey(vaultID: newest.vaultID, epoch: candidate.epoch),
                  candidate.accepts(key) else
            {
                if candidate.epoch == newest.epoch { return .needsKey(newest) }
                continue
            }
            let devices = devices(layout: layout, vault: candidate, key: key)
            return .ready(SyncGroup(vault: candidate, key: key, devices: devices))
        }
        return .needsKey(newest)
    }

    /// The vaults of the folder's group, newest first.
    static func vaults(layout: SyncFolderLayout, preferring joined: Data?) -> [SyncVault] {
        var candidates: [(vault: SyncVault, hash: String)] = []
        for url in layout.vaultFiles() {
            guard let expectedEpoch = SyncFolderLayout.vaultEpoch(fromFileName: url.lastPathComponent),
                  let data = SyncSmallFile.read(url),
                  let vault = try? SyncVault.parse(data),
                  vault.epoch == expectedEpoch else { continue }
            candidates.append((vault, data.sha256Hex))
        }
        let lowest = candidates.map(\.vault.vaultID).min(by: { $0.lexicographicallyPrecedes($1) })
        // The group this Mac joined wins over a smaller id that someone put in the folder beside it.
        guard let vaultID = joined
            .flatMap({ id in candidates.contains { $0.vault.vaultID == id } ? id : nil }) ?? lowest else
        {
            return []
        }
        return candidates.filter { $0.vault.vaultID == vaultID }
            .sorted { ($0.vault.epoch, $1.hash) > ($1.vault.epoch, $0.hash) }
            .map(\.vault)
    }

    /// The group as it stands now, or nil when the folder holds none this Mac can open.
    public static func openGroup(
        layout: SyncFolderLayout, keyStore: any SyncKeyStoring, preferring joined: Data? = nil
    ) throws
    -> SyncGroup? {
        if case let .ready(group) = try open(layout: layout, keyStore: keyStore, preferring: joined) { return group }
        return nil
    }

    static func devices(layout: SyncFolderLayout, vault: SyncVault, key: SyncKey) -> [SyncDeviceRecord] {
        layout.deviceIDs().compactMap { id in
            guard let data = SyncSmallFile.read(layout.deviceRecord(id)) else { return nil }
            return try? SyncDeviceRecord.open(
                data,
                syncKey: key,
                vaultID: vault.vaultID,
                epoch: vault.epoch,
                deviceID: id
            )
        }
    }
}
