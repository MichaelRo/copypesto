// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore

@Suite("Sync reset epoch conflict recovery & turn-on loading", .serialized, .timeLimit(.minutes(1)))
@MainActor
struct SyncResetConflictTests {
    let folder = FileManager.default.temporaryDirectory
        .appendingPathComponent("pesto-reset-conflict-\(UUID().uuidString)")
    let time = TimeBox()

    @Test("Reset Sync advances past a conflicting iCloud Keychain epoch without overwriting its key")
    func whenResetHitsExistingKeychainEpoch_thenAdvancesMonotonicallyWithoutOverwriting() async throws {
        let sharedKeyStore = ICloudSyncKeyStore(client: FakeKeychain())
        let a = try SyncMac(name: "mac-a", folder: folder, time: time, keyStore: sharedKeyStore)
        await a.controller.turnOn()
        guard case let .ready(initialGroup) = try SyncGroupManager.open(
            layout: SyncFolderLayout(root: folder), keyStore: sharedKeyStore
        ) else {
            Issue.record("expected initial group on epoch 1")
            return
        }
        #expect(initialGroup.epoch == 1)

        // Another device already wrote epoch 2 into iCloud Keychain before its vault file arrived via iCloud Drive.
        let competingKey = SyncKey.generate()
        try sharedKeyStore.saveSyncKey(competingKey, vaultID: initialGroup.vault.vaultID, epoch: 2)

        await a.controller.reset()
        guard case let .recoveryKey(newKey) = a.controller.flow else {
            Issue.record("expected recovery key after reset, got \(a.controller.flow)")
            return
        }
        guard case let .ready(afterReset) = try SyncGroupManager.open(
            layout: SyncFolderLayout(root: folder), keyStore: sharedKeyStore
        ) else {
            Issue.record("expected ready group after reset")
            return
        }
        #expect(afterReset.epoch == 3)
        #expect(afterReset.key.recoveryKey == newKey)
        // Epoch 2's pre-existing key must remain untouched (no overwrite).
        let preserved = try sharedKeyStore.syncKey(vaultID: initialGroup.vault.vaultID, epoch: 2)
        #expect(preserved?.recoveryKey == competingKey.recoveryKey)
    }

    @Test("Forced Reset Sync from needsKey also skips conflicting Keychain epochs cleanly")
    func whenForcedResetFromNeedsKeyHitsConflict_thenAdvancesMonotonically() async throws {
        let a = try SyncMac(name: "mac-a", folder: folder, time: time)
        await a.controller.turnOn()
        a.controller.cancelFlow()

        guard case let .ready(initialGroup) = try SyncGroupManager.open(
            layout: SyncFolderLayout(root: folder), keyStore: a.keyStore
        ) else {
            Issue.record("expected initial group")
            return
        }

        // Device B does not have epoch 1's key, yet iCloud Keychain already holds epoch 2 from a concurrent reset.
        let bKeyStore = ICloudSyncKeyStore(client: FakeKeychain())
        let competingKey = SyncKey.generate()
        try bKeyStore.saveSyncKey(competingKey, vaultID: initialGroup.vault.vaultID, epoch: 2)
        let b = try SyncMac(name: "mac-b", folder: folder, time: time, keyStore: bKeyStore)
        await b.controller.turnOn()
        #expect(b.controller.flow == .iCloudKeychainOff)

        await b.controller.reset()
        guard case let .recoveryKey(newKey) = b.controller.flow else {
            Issue.record("expected recovery key after forced reset, got \(b.controller.flow)")
            return
        }
        guard case let .ready(afterReset) = try SyncGroupManager.open(
            layout: SyncFolderLayout(root: folder), keyStore: bKeyStore
        ) else {
            Issue.record("expected ready group after forced reset")
            return
        }
        #expect(afterReset.epoch == 3)
        #expect(afterReset.key.recoveryKey == newKey)
        #expect(try bKeyStore.syncKey(vaultID: initialGroup.vault.vaultID, epoch: 2)?.recoveryKey == competingKey
            .recoveryKey)
    }

    @Test("Reset Sync fails with conflict when every epoch up to maxEpochAdvance is already claimed")
    func whenMaxEpochAdvanceExhausted_thenResetThrowsConflict() throws {
        let keyStore = ICloudSyncKeyStore(client: FakeKeychain())
        let layout = SyncFolderLayout(root: folder)
        let identity = SyncIdentity(deviceID: "mac-a", name: "A", keys: .generate())
        let created = try SyncGroupManager.create(layout: layout, identity: identity, keyStore: keyStore)

        for offset in 0..<SyncGroupManager.maxEpochAdvance {
            try keyStore.saveSyncKey(
                SyncKey.generate(),
                vaultID: created.group.vault.vaultID,
                epoch: created.group.epoch + 1 + offset
            )
        }

        #expect(throws: SyncKeyStoreError.conflict) {
            try SyncGroupManager.reset(layout: layout, from: created.group, identity: identity, keyStore: keyStore)
        }
    }

    @Test("turnOn surveys existing sync group off the main actor and clears loading flags")
    func whenTurnOnJoinsExistingGroup_thenSurveysCountsAndClearsFlags() async throws {
        let sharedKeyStore = ICloudSyncKeyStore(client: FakeKeychain())
        let a = try SyncMac(name: "mac-a", folder: folder, time: time, keyStore: sharedKeyStore)
        try await a.site.copy("first clip")
        try await a.site.copy("second clip")
        await a.controller.turnOn()
        await a.controller.syncNow()

        let b = try SyncMac(name: "mac-b", folder: folder, time: time, keyStore: sharedKeyStore)
        try await b.site.copy("local clip")
        await b.controller.turnOn()

        #expect(b.controller.isTurningOn == false)
        #expect(b.controller.isSurveyingGroup == false)
        #expect(b.controller.flow == .joinOffer(thisMac: 1, group: 2))
    }

    @Test("Reset Sync throws conflict instead of trapping when a vault sits at UInt32.max epoch")
    func whenVaultEpochIsUInt32Max_thenResetThrowsConflictWithoutTrapping() throws {
        let keyStore = ICloudSyncKeyStore(client: FakeKeychain())
        let layout = SyncFolderLayout(root: folder)
        let identity = SyncIdentity(deviceID: "mac-a", name: "A", keys: .generate())
        let key = SyncKey.generate()
        let maxVault = SyncVault.create(epoch: UInt32.max, syncKey: key, creator: identity.keys)
        let maxGroup = SyncGroup(vault: maxVault, key: key, devices: [])

        #expect(throws: SyncKeyStoreError.conflict) {
            try SyncGroupManager.reset(layout: layout, from: maxGroup, identity: identity, keyStore: keyStore)
        }
        #expect(throws: SyncKeyStoreError.conflict) {
            try SyncGroupManager.forceResetWithoutKey(
                layout: layout, from: maxVault, identity: identity, keyStore: keyStore
            )
        }
    }

    @Test("Failed Reset Sync preserves this device's existing grants folder")
    func whenResetFailsDueToKeychainConflict_thenExistingGrantsRemainIntact() throws {
        let keyStore = ICloudSyncKeyStore(client: FakeKeychain())
        let layout = SyncFolderLayout(root: folder)
        let identity = SyncIdentity(deviceID: "mac-a", name: "A", keys: .generate())
        let created = try SyncGroupManager.create(layout: layout, identity: identity, keyStore: keyStore)

        let grantsDir = layout.grants(identity.deviceID)
        try FileManager.default.createDirectory(at: grantsDir, withIntermediateDirectories: true)
        let marker = grantsDir.appendingPathComponent("active-grant.bin")
        try Data("grant".utf8).write(to: marker)

        for offset in 0..<SyncGroupManager.maxEpochAdvance {
            try keyStore.saveSyncKey(
                SyncKey.generate(),
                vaultID: created.group.vault.vaultID,
                epoch: created.group.epoch + 1 + offset
            )
        }

        #expect(throws: SyncKeyStoreError.conflict) {
            try SyncGroupManager.reset(layout: layout, from: created.group, identity: identity, keyStore: keyStore)
        }
        #expect(FileManager.default.fileExists(atPath: marker.path))
    }
}
