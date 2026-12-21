// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation
import SwiftData
import Testing
@testable import PestoCore

@Suite("Sync segment ordering, marks durability, and clock recovery")
@MainActor
struct SyncOrderingMarksAndClockTests {
    let layout = SyncFolderLayout(
        root: FileManager.default.temporaryDirectory.appendingPathComponent("pesto-pr3-\(UUID().uuidString)")
    )
    let time = TimeBox()

    private func pair(
        timeA: TimeBox? = nil,
        timing: SyncFolderService.Timing? = nil
    ) throws
    -> (a: SyncSite, b: SyncSite) {
        let a = try SyncSite(name: "mac-a", layout: layout, time: timeA ?? time, timing: timing)
        let b = try SyncSite(name: "mac-b", layout: layout, time: time)
        let made = try SyncGroupManager.create(
            layout: layout, identity: a.identity, keyStore: a.keyStore, now: time.now
        )
        try b.keyStore.saveSyncKey(made.group.key, vaultID: made.group.vault.vaultID, epoch: 1)
        return (a, b)
    }

    private func settle(_ sites: SyncSite...) async {
        for _ in 0..<2 {
            for site in sites {
                time.advance()
                await site.service.syncNow()
            }
        }
    }

    private func segments(_ name: String) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: layout.log(name).path)
            .filter { $0.hasSuffix(".pestolog") }.sorted()
    }

    private func relaunch(_ site: SyncSite, water: any SyncHighWaterStoring) -> SyncFolderService {
        let time = time
        return SyncFolderService(
            container: site.container, storage: site.storage, layout: layout, identity: site.identity,
            keyStore: site.keyStore, highWater: water, timing: .init(), includeSensitive: { false },
            isLocked: { false }, now: { time.now }
        )
    }

    // MARK: Out-of-order segments on first contact

    @Test("segments that arrive after a later one are still read on first contact")
    func whenLaterSegmentArrivesFirstOnFirstContact_thenEarlierSegmentsAreStillApplied() async throws {
        let (a, b) = try pair()
        for text in ["one", "two", "three"] {
            try await a.copy(text)
            time.advance()
            await a.service.syncNow()
        }
        let names = try segments("mac-a")
        #expect(names.count >= 3)
        let aside = layout.root.deletingLastPathComponent().appendingPathComponent("aside-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: aside, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: aside) }
        for name in names.dropLast() {
            try FileManager.default.moveItem(
                at: layout.log("mac-a").appendingPathComponent(name),
                to: aside.appendingPathComponent(name)
            )
        }

        await settle(b)
        for name in names.dropLast() {
            try FileManager.default.moveItem(
                at: aside.appendingPathComponent(name),
                to: layout.log("mac-a").appendingPathComponent(name)
            )
        }
        await settle(b)

        #expect(try b.texts() == ["one", "three", "two"], "status \(b.service.status)")
    }

    @Test("SyncHighWater tracks holes when a later snapshot segment arrives first and fills them later")
    func whenLaterSnapshotSegmentArrivesBeforeEarlierSnapshotSegment_thenHoleFillsWithoutMovingMarkBack() throws {
        var water = SyncHighWater()
        let secondSnapshot = SyncManifest(
            vaultID: "v1", deviceID: "mac-a", epoch: 1, firstSequence: 501, lastSequence: 700,
            recordCount: 200, bodyDigest: "d2", previousManifestHash: "prev-500", createdAt: .now,
            signerKeyID: "k1", snapshot: true
        )
        let firstSnapshot = SyncManifest(
            vaultID: "v1", deviceID: "mac-a", epoch: 1, firstSequence: 101, lastSequence: 500,
            recordCount: 400, bodyDigest: "d1", previousManifestHash: "prev-100", createdAt: .now,
            signerKeyID: "k1", snapshot: true
        )
        #expect(try water.decide(secondSnapshot, currentEpoch: 1) == .apply)
        try water.record(secondSnapshot)
        let hashAfterSecond = try secondSnapshot.hash()
        #expect(water.mark(for: "mac-a")?.sequence == 700)
        #expect(water.mark(for: "mac-a")?.holes == [.init(first: 1, last: 500)])

        #expect(try water.decide(firstSnapshot, currentEpoch: 1) == .apply)
        try water.record(firstSnapshot)
        #expect(water.mark(for: "mac-a")?.sequence == 700)
        #expect(water.mark(for: "mac-a")?.manifestHash == hashAfterSecond)
        #expect(water.mark(for: "mac-a")?.holes == [.init(first: 1, last: 100)])
        #expect(try water.decide(firstSnapshot, currentEpoch: 1) == .duplicate)
    }

    // MARK: Own log recovery across restarts

    @Test("a relaunch that sees an empty log folder waits instead of restarting sequence numbers")
    func whenRelaunchSeesEmptyLogFolder_thenItWaitsAndPreservesSequenceNumbers() async throws {
        let (a, b) = try pair()
        for text in ["one", "two"] {
            try await a.copy(text)
            time.advance()
            await a.service.syncNow()
        }
        await settle(b)
        #expect(try b.texts() == ["one", "two"])

        let log = layout.log("mac-a")
        let aside = layout.root.deletingLastPathComponent().appendingPathComponent("a-\(UUID().uuidString)")
        try FileManager.default.moveItem(at: log, to: aside)
        try FileManager.default.createDirectory(at: log, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: aside) }

        let again = relaunch(a, water: a.highWater)
        try await a.copy("three")
        time.advance()
        await again.syncNow()
        #expect(again.status == .waitingForFolder)
        #expect(try segments("mac-a").isEmpty)

        for name in try FileManager.default.contentsOfDirectory(atPath: aside.path) {
            try FileManager.default.moveItem(
                at: aside.appendingPathComponent(name),
                to: log.appendingPathComponent(name)
            )
        }
        time.advance()
        await again.syncNow()
        await settle(b)

        #expect(try b.texts() == ["one", "three", "two"], "B status \(b.service.status)")
    }

    @Test("an unparseable foreign .pestolog filename does not reset sequence numbering")
    func whenForeignPestologFilenameExists_thenRecoveryIgnoresIt() async throws {
        let (a, b) = try pair()
        try await a.copy("first")
        await settle(a, b)
        try Data("garbage".utf8).write(to: layout.log("mac-a").appendingPathComponent("z.pestolog"))

        let again = relaunch(a, water: a.highWater)
        try await a.copy("second")
        time.advance()
        await again.syncNow()
        await settle(b)

        #expect(try b.texts() == ["first", "second"])
    }

    // MARK: High-water durability and corruption handling

    @Test("SealedFile keeps the file intact when it cannot be read due to permissions, and marks stay unavailable")
    func whenSealedFileCannotBeRead_thenFileIsNotDeletedAndHighWaterWaits() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("pesto-sealed-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("sync-highwater.sealed")
        let store = SealedHighWaterStore(url: url)

        var water = SyncHighWater()
        try water.admit(vaultID: Data([1, 2, 3, 4]), epoch: 1)
        store.save(water)
        #expect(FileManager.default.fileExists(atPath: url.path))

        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: url.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path) }

        #expect(store.loadChecked() == .unavailable)
        #expect(FileManager.default.fileExists(atPath: url.path), "unreadable marks file must not be deleted")

        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
        #expect(store.loadChecked() == .loaded(water))
    }

    @Test("carrying sync marks across Clear Everything key rotation keeps other devices' cleared clips from returning")
    func whenClearEverythingRotatesKey_thenResealedMarksPreventReplay() async throws {
        let (a, b) = try pair()
        try await b.copy("from b")
        await settle(b, a)
        #expect(try a.texts() == ["from b"])

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("pesto-rot-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let fileURL = dir.appendingPathComponent("sync-highwater.sealed")

        let store = SealedHighWaterStore(url: fileURL)
        let snapshot = a.highWater.load()
        store.save(snapshot)
        try await a.storage.clearEverything()
        #expect(try a.texts().isEmpty)

        // Simulate a rotated install key by sealing the file under an unrelated key: loadChecked reports corrupt
        // without deleting the file, and resealing the snapshotted marks restores rollback protection cleanly.
        let otherKey = SymmetricKey(size: .bits256)
        let box = try AES.GCM.seal(
            JSONEncoder().encode(snapshot),
            using: otherKey,
            authenticating: Data("pesto.sealed-file:\(fileURL.lastPathComponent)".utf8)
        )
        let foreignPayload = try JSONSerialization.data(withJSONObject: [
            "nonce": Data(box.nonce).base64EncodedString(),
            "ciphertext": (Data(box.ciphertext) + Data(box.tag)).base64EncodedString()
        ])
        try foreignPayload.write(to: fileURL)
        #expect(store.loadChecked() == .corrupt)
        #expect(FileManager.default.fileExists(atPath: fileURL.path))

        store.save(snapshot)
        #expect(store.loadChecked() == .loaded(snapshot))

        let relaunched = relaunch(a, water: store)
        time.advance()
        await relaunched.syncNow()

        #expect(try a.texts().isEmpty)
        #expect(store.load().vaultFloor == snapshot.vaultFloor)
    }

    // MARK: Far-ahead clock recovery

    @Test("a device whose clock was once far ahead recovers once its clock is corrected")
    func whenClockWasFarAheadAndReturnsToNormal_thenDeviceRecoversAndPeersReceiveClips() async throws {
        let timeA = TimeBox()
        let (a, b) = try pair(timeA: timeA)
        let fourYears: TimeInterval = 126_144_000

        timeA.advance(by: fourYears)
        try await a.copy("while wrong")
        timeA.advance(by: -fourYears)
        timeA.advance()
        try await a.copy("after the fix")

        await settle(a, b)

        #expect(try b.texts().contains("after the fix"), "B status \(b.service.status)")
        #expect(try b.texts().contains("while wrong"), "B status \(b.service.status)")
        if case .upToDate = b.service.status {} else { Issue.record("expected B upToDate, got \(b.service.status)") }
    }

    // MARK: Post-Reset Sync old-epoch segments & corrupt high-water refusal

    @Test("after Reset Sync, a peer skips readable old-epoch segments without creating holes or re-reading them")
    func whenResetSyncLeavesOldEpochSegments_thenPeerSkipsWithoutHolesOrRereads() async throws {
        let (a, b) = try pair()
        try await a.copy("before-1")
        time.advance()
        await a.service.syncNow()
        try await a.copy("before-2")
        time.advance()
        await a.service.syncNow()
        await settle(b)
        let oldSegments = try segments("mac-a")
        #expect(oldSegments.count >= 2)

        guard case let .ready(group) = try SyncGroupManager.open(layout: layout, keyStore: a.keyStore) else {
            Issue.record("group did not open")
            return
        }
        let next = try SyncGroupManager.reset(
            layout: layout, from: group, identity: a.identity, keyStore: a.keyStore, now: time.now
        )
        try b.keyStore.saveSyncKey(next.group.key, vaultID: next.group.vault.vaultID, epoch: 2)

        // Sync B before A writes epoch 2: B skips A's old-epoch segments in memory without advancing persisted marks.
        await settle(b)
        #expect(b.highWater.load().mark(for: "mac-a") == nil)

        // Now A writes epoch 2; B applies it cleanly with no bogus holes.
        try await a.copy("after-reset")
        await settle(a, b)
        #expect(try b.texts().contains("after-reset"), "B status \(b.service.status)")
        let appliedMark = try #require(b.highWater.load().mark(for: "mac-a"))
        #expect(appliedMark.epoch == 2)
        #expect(appliedMark.manifestHash != SyncManifest.zeroHash)
        #expect(appliedMark.holes == nil)

        // Relaunch B with a counting probe and confirm old-epoch segments are never inspected again.
        final class ReadProbe: @unchecked Sendable {
            private let lock = NSLock()
            private var seen: [String] = []
            var names: [String] {
                lock.withLock { seen }
            }

            func record(_ url: URL) -> Bool {
                lock.withLock { seen.append(url.lastPathComponent) }
                return SyncFileAvailability.isReadable(url)
            }
        }
        let probe = ReadProbe()
        let time = time
        let bAgain = SyncFolderService(
            container: b.container, storage: b.storage, layout: layout, identity: b.identity,
            keyStore: b.keyStore, highWater: b.highWater, timing: .init(), includeSensitive: { false },
            isLocked: { false }, isReadable: { probe.record($0) }, now: { time.now }
        )
        time.advance()
        await bAgain.syncNow()
        for old in oldSegments {
            #expect(!probe.names.contains(old), "old epoch segment \(old) should not be re-read")
        }
        if case .upToDate = bAgain.status {} else { Issue.record("expected B upToDate, got \(bAgain.status)") }
    }

    @Test("a forged max-sequence older-epoch decoy file never blackholes a peer")
    func whenAttackerPlantsForgedMaxSequenceOtherEpochSegment_thenPeerIsNotBlackholed() async throws {
        let (a, b) = try pair()
        try await a.copy("epoch-1")
        await settle(a, b)

        guard case let .ready(group) = try SyncGroupManager.open(layout: layout, keyStore: a.keyStore) else {
            Issue.record("group did not open")
            return
        }
        let next = try SyncGroupManager.reset(
            layout: layout, from: group, identity: a.identity, keyStore: a.keyStore, now: time.now
        )
        try b.keyStore.saveSyncKey(next.group.key, vaultID: next.group.vault.vaultID, epoch: 2)

        // Plant an unauthenticated 29-byte decoy with epochHint = 1 and sequence = UInt64.max.
        var decoy = Data(SyncSegmentFormat.magic)
        decoy.append(Data(repeating: 0xAA, count: SyncSegmentFormat.fileIDLength))
        var oldEpoch = UInt32(1).bigEndian
        withUnsafeBytes(of: &oldEpoch) { decoy.append(contentsOf: $0) }
        decoy.append(0x00)
        let decoyURL = layout.log("mac-a").appendingPathComponent("000001-\(UInt64.max).pestolog")
        try decoy.write(to: decoyURL)

        await settle(b)
        #expect(b.highWater.load().mark(for: "mac-a") == nil)

        // Real epoch-2 clip from A must still arrive cleanly on B.
        try await a.copy("real-epoch-2")
        await settle(a, b)
        #expect(try b.texts().contains("real-epoch-2"), "B status \(b.service.status)")
    }

    @Test("a renamed copy of this device's own segment with a forged max sequence never overflows recovery")
    func whenAttackerRenamesOwnSegmentToMaxSequence_thenRecoveryIgnoresDecoyAndContinuesCleanly() async throws {
        let (a, b) = try pair()
        try await a.copy("first")
        await settle(a, b)
        let realName = try #require(segments("mac-a").first)
        let realData = try Data(contentsOf: layout.log("mac-a").appendingPathComponent(realName))
        let decoyURL = layout.log("mac-a").appendingPathComponent("000001-\(UInt64.max).pestolog")
        try realData.write(to: decoyURL)

        let aAgain = relaunch(a, water: a.highWater)
        try await a.copy("second")
        time.advance()
        await aAgain.syncNow()
        await settle(b)

        #expect(try b.texts() == ["first", "second"], "A: \(aAgain.status), B: \(b.service.status)")
    }

    @Test("after Reset Sync, an evicted old-epoch placeholder does not stall once epoch 2 starts")
    func whenOldEpochSegmentIsEvictedAfterResetSync_thenPeerSkipsPlaceholderToEpochStart() async throws {
        let (a, b) = try pair()
        try await a.copy("epoch-1-clip")
        await settle(a, b)
        let oldNames = try Set(segments("mac-a"))
        #expect(!oldNames.isEmpty)

        guard case let .ready(group) = try SyncGroupManager.open(layout: layout, keyStore: a.keyStore) else {
            Issue.record("group did not open")
            return
        }
        let next = try SyncGroupManager.reset(
            layout: layout, from: group, identity: a.identity, keyStore: a.keyStore, now: time.now
        )
        try b.keyStore.saveSyncKey(next.group.key, vaultID: next.group.vault.vaultID, epoch: 2)

        try await a.copy("epoch-2-clip")
        await settle(a)

        // Simulate iCloud evicting A's epoch-1 log file(s) while epoch-2 segments are present on disk.
        let time = time
        let bWithEvictedOld = SyncFolderService(
            container: b.container, storage: b.storage, layout: layout, identity: b.identity,
            keyStore: b.keyStore, highWater: b.highWater, timing: .init(), includeSensitive: { false },
            isLocked: { false },
            isReadable: { url in
                if oldNames.contains(url.lastPathComponent) { return false }
                return SyncFileAvailability.isReadable(url)
            },
            now: { time.now }
        )
        for _ in 0..<2 {
            time.advance()
            await bWithEvictedOld.syncNow()
        }

        #expect(try b.texts().contains("epoch-2-clip"), "status \(bWithEvictedOld.status)")
        #expect(b.highWater.load().mark(for: "mac-a")?.holes == nil)
        if case .upToDate = bWithEvictedOld.status {} else {
            Issue.record("expected B upToDate, got \(bWithEvictedOld.status)")
        }
    }

    @Test("a corrupt local sync progress file refuses sync and recovers cleanly when Reset Sync runs")
    func whenHighWaterFileIsCorrupt_thenSyncRefusesAndResetSyncRecovers() async throws {
        let (a, _) = try pair()
        try await a.copy("kept-clip")
        await settle(a)

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("pesto-corrupt-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let fileURL = dir.appendingPathComponent("sync-highwater.sealed")
        let corruptBytes = Data("not-valid-sealed-json".utf8)
        try corruptBytes.write(to: fileURL)

        let store = SealedHighWaterStore(url: fileURL)
        #expect(store.loadChecked() == .corrupt)

        let service = relaunch(a, water: store)
        time.advance()
        await service.syncNow()
        #expect(service.status == .refused(SyncCopy.corruptSyncState(.mac)))
        #expect(try Data(contentsOf: fileURL) == corruptBytes)

        // Now run Reset Sync through SyncController: it must reseal high-water and recover sync cleanly.
        let defaults = ThrowawayDefaults.make()
        defaults.set(true, for: Setting.syncEnabled)
        let time = time
        var env = SyncController.Environment(
            container: a.container, storage: a.storage, folder: layout.root, keyStore: a.keyStore,
            deviceKeys: KeychainDeviceKeyStore(secrets: a.secrets), highWater: store, defaults: defaults,
            deviceID: a.identity.deviceID, deviceName: "Mac A"
        )
        env.now = { time.now }
        env.timing.batchWindow = .milliseconds(20)
        env.timing.pollInterval = .seconds(3600)
        let controller = SyncController(env)
        controller.resumeIfEnabled()
        defer { controller.suspend() }
        await controller.syncNow()
        #expect(controller.status == .refused(SyncCopy.corruptSyncState(.mac)))

        await controller.reset()
        if case .loaded = store.loadChecked() {} else {
            Issue.record("expected high-water file to be resealed after Reset Sync, got \(store.loadChecked())")
        }
        if case .upToDate = controller.status {} else {
            Issue.record("expected Reset Sync to recover to upToDate, got \(controller.status)")
        }
    }
}
