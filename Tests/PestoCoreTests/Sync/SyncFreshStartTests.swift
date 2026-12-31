// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation
import Testing
@testable import PestoCore

@Suite("A device that lost its history key joins sync as a new one (ADR 0017)", .serialized, .timeLimit(.minutes(1)))
@MainActor
final class SyncFreshStartTests {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("pesto-fresh-\(UUID().uuidString)")
    let time = TimeBox()
    let defaults = ThrowawayDefaults.make()

    init() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: folder)
    }

    private var marks: URL {
        folder.appendingPathComponent("marks.sealed")
    }

    @Test("the old device ID, sync's switch and the marks sealed under the lost key do not carry over")
    func whenStartingFresh_thenNothingOfTheOldDeviceIsLeft() throws {
        try Data("sealed under a key that is gone".utf8).write(to: marks)
        defaults.set("old-iphone", for: Setting.deviceID)
        defaults.set(2, for: Setting.syncDeviceSerial)
        defaults.set(true, for: Setting.syncEnabled)
        let clock = SyncClock(deviceID: "old-iphone", defaults: defaults, now: { .distantFuture })
        let stamped = clock.next()

        try SyncFreshStart.begin(marks: marks, defaults: defaults)

        #expect(SyncClock(deviceID: "new", defaults: defaults).next() < stamped, "a skewed clock does not carry over")
        #expect(!FileManager.default.fileExists(atPath: marks.path))
        let id: String = defaults.value(for: Setting.deviceID)
        #expect(UUID(uuidString: id) != nil)
        #expect(defaults.value(for: Setting.syncDeviceSerial) == 0)
        #expect(!defaults.value(for: Setting.syncEnabled))
    }

    @Test("sync's state without a key came from another device; with its key, or on a new install, nothing is reset")
    func whenStateCameWithoutItsKey_thenAFreshStartIsNeeded() throws {
        #expect(!SyncFreshStart.isNeeded(keyIsMissing: true, marks: marks, defaults: defaults))
        defaults.set(true, for: Setting.syncEnabled)
        #expect(SyncFreshStart.isNeeded(keyIsMissing: true, marks: marks, defaults: defaults))
        #expect(!SyncFreshStart.isNeeded(keyIsMissing: false, marks: marks, defaults: defaults))
        defaults.set(false, for: Setting.syncEnabled)
        try Data("marks".utf8).write(to: marks)
        #expect(SyncFreshStart.isNeeded(keyIsMissing: true, marks: marks, defaults: defaults))
    }

    @Test("only a launch that finds no key and no clips starts sync fresh by itself")
    func whenLaunching_thenOnlyAMissingKeyStartsFresh() throws {
        defaults.set("old", for: Setting.deviceID)
        defaults.set(true, for: Setting.syncEnabled)
        for decision in [KeyStartupDecision.ready, .keychainUnavailable, .keyMissingWithExistingData] {
            try SyncFreshStart.beginIfCarriedOver(after: decision, marks: marks, defaults: defaults)
            #expect(defaults.value(for: Setting.deviceID) as String == "old")
        }
        try SyncFreshStart.beginIfCarriedOver(after: .freshInstall, marks: marks, defaults: defaults)
        #expect(defaults.value(for: Setting.deviceID) as String != "old")
        #expect(!defaults.value(for: Setting.syncEnabled))
    }

    @Test("a device that never synced starts fresh without an error")
    func whenThereAreNoMarks_thenNothingFails() throws {
        try SyncFreshStart.begin(marks: marks, defaults: defaults)
        #expect(!defaults.value(for: Setting.syncEnabled))
    }

    @Test("a new phone filled from the old one's iCloud backup gets the synced clips, and the old phone keeps its log")
    func whenMovedToANewPhone_thenClipsComeBackAndTheOldPhoneStays() async throws {
        let shared = folder.appendingPathComponent("sync")
        let keyStore = ICloudSyncKeyStore(client: FakeKeychain())
        let old = try SyncMac(name: "old-phone", folder: shared, time: time, keyStore: keyStore, deviceKind: .iPhone)
        await old.controller.turnOn()
        old.controller.cancelFlow()
        try await old.site.copy("kept by sync")
        time.advance()
        await old.controller.syncNow()

        // What an iCloud backup brings over: the preferences and the marks, but not the key they are sealed under.
        defaults.set("old-phone", for: Setting.deviceID)
        defaults.set(true, for: Setting.syncEnabled)
        try Data("sealed under the old phone's key".utf8).write(to: marks)
        try SyncFreshStart.begin(marks: marks, defaults: defaults)
        let newID: String = defaults.value(for: Setting.deviceID)

        let layout = SyncFolderLayout(root: shared)
        let site = try SyncSite(name: newID, layout: layout, time: time)
        var environment = SyncController.Environment(
            container: site.container, storage: site.storage, folder: shared, keyStore: keyStore,
            deviceKeys: KeychainDeviceKeyStore(secrets: MemorySecrets()),
            highWater: SealedHighWaterStore(url: marks), defaults: defaults,
            deviceID: newID, deviceName: "New iPhone"
        )
        environment.now = { [time] in time.now }
        environment.deviceKind = .iPhone
        environment.timing.batchWindow = .milliseconds(20)
        environment.timing.pollInterval = .seconds(3600)
        let new = SyncController(environment)
        await new.turnOn()
        new.confirmJoin()
        for _ in 0..<2 {
            time.advance()
            await new.syncNow()
            time.advance()
            await old.controller.syncNow()
        }

        #expect(try site.texts() == ["kept by sync"])
        #expect(try old.clips() == ["kept by sync"])
        #expect(Set(old.controller.devices.map(\.id)) == ["old-phone", newID])
    }
}
