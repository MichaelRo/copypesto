// SPDX-License-Identifier: MIT
import Foundation
import SwiftData
@testable import PestoCore

@MainActor
final class SyncMac {
    let container: ModelContainer
    let storage: StorageService
    let secrets = MemorySecrets()
    let defaults = ThrowawayDefaults.make()
    let keyStore: any SyncKeyStoring
    let controller: SyncController
    let site: SyncSite
    let lock = HistoryLockSwitch()
    let environment: SyncController.Environment

    init(
        name: String, folder: URL, time: TimeBox, keyStore: (any SyncKeyStoring)? = nil,
        deviceKind: SyncDeviceKind = .mac
    ) throws {
        site = try SyncSite(name: name, layout: SyncFolderLayout(root: folder), time: time)
        container = site.container
        storage = site.storage
        self.keyStore = keyStore ?? site.keyStore
        var environment = SyncController.Environment(
            container: container, storage: storage, folder: folder, keyStore: self.keyStore,
            deviceKeys: KeychainDeviceKeyStore(secrets: secrets), highWater: MemoryHighWater(), defaults: defaults,
            deviceID: name, deviceName: "\(name)’s Mac"
        )
        environment.now = { time.now }
        let lock = lock
        environment.isLocked = { lock.check() }
        environment.deviceKind = deviceKind
        environment.timing.batchWindow = .milliseconds(20)
        environment.timing.pollInterval = .seconds(3600)
        self.environment = environment
        controller = SyncController(environment)
    }

    /// The same store, keys, preferences and high-water marks under a new controller, as after a relaunch. Drive only
    /// the new one afterwards.
    func relaunched() -> SyncController {
        controller.suspend()
        return SyncController(environment)
    }

    /// A new controller over the same state with no clean-up from the old one, as after the app was killed.
    func relaunchedAfterKill() -> SyncController {
        SyncController(environment)
    }

    /// The high-water record as a Pesto from before the unsent-history repair wrote it.
    func forgetUnstampedRepair() {
        var water = environment.highWater.load()
        water.sentUnstampedHistory = nil
        environment.highWater.save(water)
    }

    func clips() throws -> [String] {
        try site.texts()
    }

    func waitWhilePairing() async throws {
        let deadline = ContinuousClock.now + .seconds(20)
        while case .pairing = controller.flow, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
    }
}
