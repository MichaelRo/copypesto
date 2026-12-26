// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore

extension SyncControllerTests {
    @Test("a closed key pauses sync, asks nothing, and sync goes on once it is open", arguments: [
        "syncDeviceKeys", ".1"
    ])
    func whenAKeyIsClosed_thenSyncWaits(closed: String) async throws {
        let stored = MemorySecrets()
        let a = try SyncMac(
            name: "mac-a", folder: folder, time: time, keyStore: ThisDeviceSyncKeyStore(secrets: stored)
        )
        await a.controller.turnOn()
        let syncKeys = ClosedSecrets([closed], stored: stored)
        let deviceKeys = ClosedSecrets([closed], stored: a.secrets)
        let again = SyncController({
            var environment = SyncController.Environment(
                container: a.container, storage: a.storage, folder: folder,
                keyStore: ThisDeviceSyncKeyStore(secrets: syncKeys),
                deviceKeys: KeychainDeviceKeyStore(secrets: deviceKeys), highWater: MemoryHighWater(),
                defaults: a.defaults, deviceID: "mac-a", deviceName: "mac-a’s Mac"
            )
            environment.now = { self.time.now }
            return environment
        }())
        again.resumeIfEnabled()
        await again.syncNow()
        #expect(again.status == .keyClosed)
        #expect(again.isEnabled)

        syncKeys.openAll()
        deviceKeys.openAll()
        await again.resumeWithOpenKeys()
        #expect(syncKeys.asked.isEmpty && deviceKeys.asked.isEmpty)
        if case .upToDate = again.status {} else { Issue.record("status \(again.status)") }
    }
}
