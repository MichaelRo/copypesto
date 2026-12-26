// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore

extension SyncControllerTests {
    @MainActor
    private struct Reopened {
        let controller: SyncController
        let syncKeys: ClosedSecrets
        let deviceKeys: ClosedSecrets

        func openAll() {
            syncKeys.openAll()
            deviceKeys.openAll()
        }
    }

    @Test("a closed key pauses sync, asks nothing, and sync goes on once it is open", arguments: [
        "syncDeviceKeys", ".1"
    ])
    func whenAKeyIsClosed_thenSyncWaits(closed: String) async throws {
        let mac = try await reopened(closed: closed)
        let again = mac.controller
        again.resumeIfEnabled()
        await again.syncNow()
        #expect(again.status == .keyClosed)
        #expect(again.isEnabled)

        mac.openAll()
        await again.resumeWithOpenKeys()
        #expect(mac.syncKeys.asked.isEmpty && mac.deviceKeys.asked.isEmpty)
        if case .upToDate = again.status {} else { Issue.record("status \(again.status)") }
    }

    @Test("leaving with a closed key changes nothing, and once it is open the goodbye is signed", arguments: [
        "syncDeviceKeys", ".1"
    ])
    func whenLeavingWithAClosedKey_thenNothingIsHalfDone(closed: String) async throws {
        let mac = try await reopened(closed: closed)
        let again = mac.controller
        let layout = SyncFolderLayout(root: folder)
        again.leave()
        #expect(again.flow == .failed(SyncCopy.keysNeededToLeave(.mac)))
        #expect(again.isEnabled)
        #expect(FileManager.default.fileExists(atPath: layout.device("mac-a").path))
        #expect(!FileManager.default.fileExists(atPath: layout.leftMarker("mac-a").path))

        mac.openAll()
        again.leave()
        #expect(!again.isEnabled)
        #expect(!FileManager.default.fileExists(atPath: layout.device("mac-a").path))
        #expect(try !Data(contentsOf: layout.leftMarker("mac-a")).isEmpty)
    }

    @Test("of all the keys that resets left behind, only the newest is asked for")
    func whenSyncWasReset_thenTheNewestVaultCounts() async throws {
        let a = try SyncMac(name: "mac-a", folder: folder, time: time)
        await a.controller.turnOn()
        await a.controller.reset()
        await a.controller.reset()
        let vaults = SyncGroupManager.vaults(layout: SyncFolderLayout(root: folder), preferring: nil)
        #expect(vaults.map(\.epoch) == vaults.map(\.epoch).sorted(by: >))
        #expect(vaults.first?.epoch == 3)
    }

    /// The same Mac after a relaunch, with one of its keys closed.
    private func reopened(closed: String) async throws -> Reopened {
        let stored = MemorySecrets()
        let a = try SyncMac(
            name: "mac-a", folder: folder, time: time, keyStore: ThisDeviceSyncKeyStore(secrets: stored)
        )
        await a.controller.turnOn()
        let syncKeys = ClosedSecrets([closed], stored: stored)
        let deviceKeys = ClosedSecrets([closed], stored: a.secrets)
        var environment = SyncController.Environment(
            container: a.container, storage: a.storage, folder: folder,
            keyStore: ThisDeviceSyncKeyStore(secrets: syncKeys),
            deviceKeys: KeychainDeviceKeyStore(secrets: deviceKeys), highWater: MemoryHighWater(),
            defaults: a.defaults, deviceID: "mac-a", deviceName: "mac-a’s Mac"
        )
        environment.now = { self.time.now }
        return Reopened(controller: SyncController(environment), syncKeys: syncKeys, deviceKeys: deviceKeys)
    }
}
