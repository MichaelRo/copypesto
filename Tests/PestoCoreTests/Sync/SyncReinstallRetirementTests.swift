// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore

@Suite("Reinstall duplicate device retirement and contextual hint (ADR 0017)", .serialized, .timeLimit(.minutes(1)))
@MainActor
final class SyncReinstallRetirementTests {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("pesto-reinstall-\(UUID().uuidString)")
    let time = TimeBox()
    var layout: SyncFolderLayout {
        SyncFolderLayout(root: folder)
    }

    deinit {
        try? FileManager.default.removeItem(at: folder)
    }

    private func settle(_ controllers: SyncController...) async {
        for _ in 0..<2 {
            for controller in controllers {
                time.advance()
                await controller.syncNow()
            }
        }
    }

    @Test(
        "reinstalling with surviving Keychain device keys retires the old deviceID after ingesting and adopting clips"
    )
    func whenReinstalledWithSameDeviceKeys_thenOldDeviceIsRetiredAndClipsAdopted() async throws {
        let sharedKeyStore = ICloudSyncKeyStore(client: FakeKeychain())
        let firstMac = try SyncMac(name: "mac-a", folder: folder, time: time, keyStore: sharedKeyStore)
        await firstMac.controller.turnOn()
        firstMac.controller.cancelFlow()

        let peer = try SyncMac(name: "mac-peer", folder: folder, time: time, keyStore: sharedKeyStore)
        await peer.controller.turnOn()
        peer.controller.confirmJoin()
        await settle(firstMac.controller, peer.controller)

        try await firstMac.site.copy("clip from old install")
        await settle(firstMac.controller, peer.controller)
        #expect(try peer.clips() == ["clip from old install"])

        // Simulate app reinstall on firstMac: brand-new store & new deviceID, but same surviving Keychain device keys.
        firstMac.controller.suspend()
        time.advance(by: 60)
        let reinstalledSite = try SyncSite(name: "mac-a-v2", layout: layout, time: time)
        var env = SyncController.Environment(
            container: reinstalledSite.container,
            storage: reinstalledSite.storage,
            folder: folder,
            keyStore: sharedKeyStore,
            deviceKeys: KeychainDeviceKeyStore(secrets: firstMac.secrets),
            highWater: MemoryHighWater(),
            defaults: ThrowawayDefaults.make(),
            deviceID: "mac-a-v2",
            deviceName: "mac-a’s Mac"
        )
        env.now = { [time] in time.now }
        env.timing.batchWindow = .milliseconds(20)
        env.timing.pollInterval = .seconds(3600)
        let reinstalled = SyncController(env)

        await reinstalled.turnOn()
        reinstalled.confirmJoin()
        await settle(reinstalled, peer.controller)

        #expect(try reinstalledSite.texts() == ["clip from old install"])
        #expect(reinstalled.devices.map(\.id) == ["mac-a-v2", "mac-peer"])
        #expect(peer.controller.devices.map(\.id) == ["mac-peer", "mac-a-v2"])
        #expect(FileManager.default.fileExists(atPath: layout.leftMarker("mac-a").path))
        #expect(!FileManager.default.fileExists(atPath: layout.device("mac-a").path))
    }

    @Test("reinstall does not retire an old install whose head declares segments not yet delivered")
    func whenOldInstallHasUndeliveredSegments_thenRetirementWaits() async throws {
        let sharedKeyStore = ICloudSyncKeyStore(client: FakeKeychain())
        let firstMac = try SyncMac(name: "mac-a", folder: folder, time: time, keyStore: sharedKeyStore)
        await firstMac.controller.turnOn()
        firstMac.controller.cancelFlow()
        try await firstMac.site.copy("first clip")
        await settle(firstMac.controller)
        firstMac.controller.suspend()

        // Remove the segment file while leaving head.pestohead claiming lastSequence >= 1 (simulating iCloud lag).
        let logDir = layout.log("mac-a")
        for file in (try? FileManager.default.contentsOfDirectory(at: logDir, includingPropertiesForKeys: nil)) ?? [] {
            try FileManager.default.removeItem(at: file)
        }

        time.advance(by: 60)
        let reinstalledSite = try SyncSite(name: "mac-a-v2", layout: layout, time: time)
        var env = SyncController.Environment(
            container: reinstalledSite.container,
            storage: reinstalledSite.storage,
            folder: folder,
            keyStore: sharedKeyStore,
            deviceKeys: KeychainDeviceKeyStore(secrets: firstMac.secrets),
            highWater: MemoryHighWater(),
            defaults: ThrowawayDefaults.make(),
            deviceID: "mac-a-v2",
            deviceName: "mac-a’s Mac"
        )
        env.now = { [time] in time.now }
        env.timing.batchWindow = .milliseconds(20)
        env.timing.pollInterval = .seconds(3600)
        let reinstalled = SyncController(env)

        await reinstalled.turnOn()
        reinstalled.confirmJoin()
        await settle(reinstalled)

        #expect(!FileManager.default.fileExists(atPath: layout.leftMarker("mac-a").path))
        #expect(FileManager.default.fileExists(atPath: layout.device("mac-a").path))
    }

    @Test("reinstall does not retire an old install whose head shows activity after the new install was created")
    func whenOldInstallHasNewerHeadActivity_thenRetirementDoesNotRun() async throws {
        let sharedKeyStore = ICloudSyncKeyStore(client: FakeKeychain())
        let firstMac = try SyncMac(name: "mac-a", folder: folder, time: time, keyStore: sharedKeyStore)
        await firstMac.controller.turnOn()
        firstMac.controller.cancelFlow()
        try await firstMac.site.copy("earlier clip")
        await settle(firstMac.controller)

        // New install joins at t+60, then old install writes a newer clip/head at t+120 (live activity!).
        time.advance(by: 60)
        let reinstalledSite = try SyncSite(name: "mac-a-v2", layout: layout, time: time)
        var env = SyncController.Environment(
            container: reinstalledSite.container,
            storage: reinstalledSite.storage,
            folder: folder,
            keyStore: sharedKeyStore,
            deviceKeys: KeychainDeviceKeyStore(secrets: firstMac.secrets),
            highWater: MemoryHighWater(),
            defaults: ThrowawayDefaults.make(),
            deviceID: "mac-a-v2",
            deviceName: "mac-a’s Mac"
        )
        env.now = { [time] in time.now }
        env.timing.batchWindow = .milliseconds(20)
        env.timing.pollInterval = .seconds(3600)
        // Write old install's newer head first at a future timestamp relative to reinstalled's createdAt.
        let reinstalled = SyncController(env)
        let createdAt = time.now
        let group = try SyncGroupManager.open(layout: layout, keyStore: sharedKeyStore)
        if case let .ready(readyGroup) = group {
            let keys = try #require(try KeychainDeviceKeyStore(secrets: firstMac.secrets).deviceKeys())
            _ = try SyncGroupManager.writeDeviceRecord(
                layout: layout, vault: readyGroup.vault, key: readyGroup.key,
                identity: SyncIdentity(deviceID: "mac-a-v2", name: "mac-a’s Mac", keys: keys),
                now: createdAt
            )
        }
        time.advance(by: 120)
        try await firstMac.site.copy("live activity after reinstall")
        await firstMac.controller.syncNow()

        await reinstalled.turnOn()
        reinstalled.confirmJoin()
        await settle(reinstalled)

        #expect(!FileManager.default.fileExists(atPath: layout.leftMarker("mac-a").path))
        #expect(FileManager.default.fileExists(atPath: layout.device("mac-a").path))
    }

    @Test("duplicate device names surface the reinstall reset hint in the Devices in This Sync footer")
    func whenDuplicateDeviceNamePresent_thenFooterShowsReinstallHint() {
        let standard = SyncDeviceEntry.footer(.mac, hasDuplicateName: false)
        let duplicate = SyncDeviceEntry.footer(.mac, hasDuplicateName: true)
        #expect(!standard.contains("reinstall"))
        #expect(duplicate.contains("Seeing the same device twice after a reinstall?"))
        #expect(duplicate.contains("Reset Sync to clear the old device."))
    }

    @Test("reinstall does not retire an old install when head.pestohead is missing or unhydrated")
    func whenOldInstallHeadIsMissing_thenRetirementDoesNotRun() async throws {
        let sharedKeyStore = ICloudSyncKeyStore(client: FakeKeychain())
        let firstMac = try SyncMac(name: "mac-a", folder: folder, time: time, keyStore: sharedKeyStore)
        await firstMac.controller.turnOn()
        firstMac.controller.cancelFlow()
        try await firstMac.site.copy("clip before reinstall")
        await settle(firstMac.controller)

        // Remove head.pestohead to simulate an unhydrated or missing head file.
        try? FileManager.default.removeItem(at: layout.head("mac-a"))

        time.advance(by: 60)
        let reinstalledSite = try SyncSite(name: "mac-a-v2", layout: layout, time: time)
        var env = SyncController.Environment(
            container: reinstalledSite.container,
            storage: reinstalledSite.storage,
            folder: folder,
            keyStore: sharedKeyStore,
            deviceKeys: KeychainDeviceKeyStore(secrets: firstMac.secrets),
            highWater: MemoryHighWater(),
            defaults: ThrowawayDefaults.make(),
            deviceID: "mac-a-v2",
            deviceName: "mac-a’s Mac"
        )
        env.now = { [time] in time.now }
        env.timing.batchWindow = .milliseconds(20)
        env.timing.pollInterval = .seconds(3600)
        let reinstalled = SyncController(env)

        await reinstalled.turnOn()
        reinstalled.confirmJoin()
        await settle(reinstalled)

        #expect(!FileManager.default.fileExists(atPath: layout.leftMarker("mac-a").path))
        #expect(FileManager.default.fileExists(atPath: layout.device("mac-a").path))
    }
}
