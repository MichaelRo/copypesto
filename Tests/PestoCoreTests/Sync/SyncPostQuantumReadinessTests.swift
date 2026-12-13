// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore

@Suite("Post-quantum sync readiness evaluation")
struct SyncPostQuantumReadinessTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func makeTempLayout() throws -> SyncFolderLayout {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("pq-readiness-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return SyncFolderLayout(root: root)
    }

    private func pqKeys() throws -> SyncDeviceKeys {
        try #require(PostQuantumSupport.isAvailable ? SyncDeviceKeys.generate(includePostQuantum: true) : nil)
    }

    @Test("new PQ sync group with PQ creator and PQ peers is upToDate and never triggers suggestion")
    func whenNewPQSyncGroup_thenUpToDate() throws {
        let layout = try makeTempLayout()
        defer { try? FileManager.default.removeItem(at: layout.root) }

        let creator = try pqKeys()
        let peer = try pqKeys()
        let syncKey = SyncKey.generate()
        let vault = SyncVault.create(epoch: 1, syncKey: syncKey, creator: creator)
        let devices = [
            SyncDeviceRecord(deviceID: "mac-1", name: "Mac", keys: creator.publicKeys, epoch: 1, createdAt: now),
            SyncDeviceRecord(deviceID: "ios-1", name: "iPhone", keys: peer.publicKeys, epoch: 1, createdAt: now)
        ]
        let group = SyncGroup(vault: vault, key: syncKey, devices: devices)

        let readiness = SyncPostQuantumReadiness.evaluate(
            group: group, layout: layout, postQuantumAvailable: true
        )
        #expect(readiness == .upToDate)
    }

    @Test("old v1 vault with all verified peers having PQ keys is readyToRotate")
    func whenV1VaultAndAllPeersPQ_thenReadyToRotate() throws {
        let layout = try makeTempLayout()
        defer { try? FileManager.default.removeItem(at: layout.root) }

        let oldCreator = SyncDeviceKeys.generate(includePostQuantum: false)
        let macPQ = try pqKeys()
        let phonePQ = try pqKeys()
        let syncKey = SyncKey.generate()
        let vault = SyncVault.create(epoch: 1, syncKey: syncKey, creator: oldCreator)
        let devices = [
            SyncDeviceRecord(deviceID: "mac-1", name: "Mac", keys: macPQ.publicKeys, epoch: 1, createdAt: now),
            SyncDeviceRecord(deviceID: "ios-1", name: "iPhone", keys: phonePQ.publicKeys, epoch: 1, createdAt: now)
        ]
        let group = SyncGroup(vault: vault, key: syncKey, devices: devices)

        let readiness = SyncPostQuantumReadiness.evaluate(
            group: group, layout: layout, postQuantumAvailable: true
        )
        #expect(readiness == .readyToRotate(epoch: 1))
    }

    @Test("old v1 vault with one classical peer waits for peers")
    func whenV1VaultAndOneClassicalPeer_thenWaitingForPeers() throws {
        let layout = try makeTempLayout()
        defer { try? FileManager.default.removeItem(at: layout.root) }

        let oldCreator = SyncDeviceKeys.generate(includePostQuantum: false)
        let macPQ = try pqKeys()
        let phoneClassical = SyncDeviceKeys.generate(includePostQuantum: false)
        let syncKey = SyncKey.generate()
        let vault = SyncVault.create(epoch: 1, syncKey: syncKey, creator: oldCreator)
        let devices = [
            SyncDeviceRecord(deviceID: "mac-1", name: "Mac", keys: macPQ.publicKeys, epoch: 1, createdAt: now),
            SyncDeviceRecord(
                deviceID: "ios-1", name: "iPhone", keys: phoneClassical.publicKeys, epoch: 1, createdAt: now
            )
        ]
        let group = SyncGroup(vault: vault, key: syncKey, devices: devices)

        let readiness = SyncPostQuantumReadiness.evaluate(
            group: group, layout: layout, postQuantumAvailable: true
        )
        #expect(readiness == .waitingForPeers(count: 1))
    }

    @Test("v2 vault with a verified lingering v1 grant for current epoch is readyToRotate")
    func whenV2VaultHasActiveEpochV1Grant_thenReadyToRotate() throws {
        let layout = try makeTempLayout()
        defer { try? FileManager.default.removeItem(at: layout.root) }

        let approverPQ = try pqKeys()
        // Same classical identity before upgrading to OS 26 PQ keys (same keyID).
        let approverClassical = SyncDeviceKeys(signing: approverPQ.signing, agreement: approverPQ.agreement)
        let joinerPQ = try pqKeys()
        let syncKey = SyncKey.generate()
        let vault = SyncVault.create(epoch: 2, syncKey: syncKey, creator: approverPQ)

        let request = try SyncJoinRequest(
            deviceID: "ios-1",
            name: "iPhone",
            keys: joinerPQ.publicKeys,
            vaultID: vault.vaultID,
            approverKeyID: approverClassical.publicKeys.keyID,
            createdAt: now
        ).signed(by: joinerPQ)
        let v1Grant = try SyncGrant.seal(
            key: syncKey, vaultID: vault.vaultID, epoch: 2, to: request, approver: approverClassical
        )
        try FileManager.default.createDirectory(at: layout.grants("mac-1"), withIntermediateDirectories: true)
        try v1Grant.serialized().write(to: layout.grants("mac-1").appendingPathComponent("ios-1.pestogrant"))

        let devices = [
            SyncDeviceRecord(deviceID: "mac-1", name: "Mac", keys: approverPQ.publicKeys, epoch: 2, createdAt: now),
            SyncDeviceRecord(deviceID: "ios-1", name: "iPhone", keys: joinerPQ.publicKeys, epoch: 2, createdAt: now)
        ]
        let group = SyncGroup(vault: vault, key: syncKey, devices: devices)

        let readiness = SyncPostQuantumReadiness.evaluate(
            group: group, layout: layout, postQuantumAvailable: true
        )
        #expect(readiness == .readyToRotate(epoch: 2))
    }

    @Test("untrusted or forged v1 grant on v2 vault is ignored and stays upToDate")
    func whenUntrustedOrForgedV1GrantPresent_thenIgnoredAndUpToDate() throws {
        let layout = try makeTempLayout()
        defer { try? FileManager.default.removeItem(at: layout.root) }

        let creator = try pqKeys()
        let peer = try pqKeys()
        let attacker = SyncDeviceKeys.generate(includePostQuantum: false)
        let syncKey = SyncKey.generate()
        let vault = SyncVault.create(epoch: 2, syncKey: syncKey, creator: creator)

        let request = try SyncJoinRequest(
            deviceID: "ios-1",
            name: "iPhone",
            keys: peer.publicKeys,
            vaultID: vault.vaultID,
            approverKeyID: attacker.publicKeys.keyID,
            createdAt: now
        ).signed(by: peer)
        let forgedGrant = try SyncGrant.seal(
            key: syncKey, vaultID: vault.vaultID, epoch: 2, to: request, approver: attacker
        )
        try FileManager.default.createDirectory(at: layout.grants("mac-1"), withIntermediateDirectories: true)
        try forgedGrant.serialized().write(to: layout.grants("mac-1").appendingPathComponent("spoof.pestogrant"))
        try FileManager.default.createDirectory(at: layout.grants("rogue-1"), withIntermediateDirectories: true)
        try forgedGrant.serialized().write(to: layout.grants("rogue-1").appendingPathComponent("spoof2.pestogrant"))

        let devices = [
            SyncDeviceRecord(deviceID: "mac-1", name: "Mac", keys: creator.publicKeys, epoch: 2, createdAt: now),
            SyncDeviceRecord(deviceID: "ios-1", name: "iPhone", keys: peer.publicKeys, epoch: 2, createdAt: now)
        ]
        let group = SyncGroup(vault: vault, key: syncKey, devices: devices)

        let readiness = SyncPostQuantumReadiness.evaluate(
            group: group, layout: layout, postQuantumAvailable: true
        )
        #expect(readiness == .upToDate)
    }

    @Test("below OS 26 returns notApplicable")
    func whenPostQuantumUnavailable_thenNotApplicable() throws {
        let layout = try makeTempLayout()
        defer { try? FileManager.default.removeItem(at: layout.root) }

        let oldCreator = SyncDeviceKeys.generate(includePostQuantum: false)
        let syncKey = SyncKey.generate()
        let vault = SyncVault.create(epoch: 1, syncKey: syncKey, creator: oldCreator)
        let devices = [
            SyncDeviceRecord(deviceID: "mac-1", name: "Mac", keys: oldCreator.publicKeys, epoch: 1, createdAt: now)
        ]
        let group = SyncGroup(vault: vault, key: syncKey, devices: devices)

        let readiness = SyncPostQuantumReadiness.evaluate(
            group: group, layout: layout, postQuantumAvailable: false
        )
        #expect(readiness == .notApplicable)
    }
}
