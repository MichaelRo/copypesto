// SPDX-License-Identifier: MIT
import Foundation
import SwiftData
import Testing
@testable import PestoCore

private final class HookedHighWater: SyncHighWaterStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var value: SyncHighWater
    var onSave: ((SyncHighWater) -> Void)?

    init(_ value: SyncHighWater) {
        self.value = value
    }

    func load() -> SyncHighWater {
        lock.withLock { value }
    }

    func save(_ new: SyncHighWater) {
        lock.withLock { value = new }
        onSave?(new)
    }
}

@Suite("Sync epoch reset, tombstones, and interrupted restamp")
@MainActor
struct SyncEpochResetTests {
    let layout = SyncFolderLayout(
        root: FileManager.default.temporaryDirectory.appendingPathComponent("pesto-epoch-\(UUID().uuidString)")
    )
    let time = TimeBox()

    private func pair() throws -> (a: SyncSite, b: SyncSite) {
        let a = try SyncSite(name: "mac-a", layout: layout, time: time)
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

    @Test("edits and deletions made after Reset Sync survive another device joining later")
    func whenOtherDeviceJoinsAfterResetSync_thenNewerEditAndDeletionSurvive() async throws {
        let (a, b) = try pair()
        try await a.copy("edited")
        try await a.copy("deleted")
        await settle(a, b)
        #expect(try b.texts() == ["deleted", "edited"])

        guard case let .ready(group) = try SyncGroupManager.open(layout: layout, keyStore: a.keyStore) else {
            Issue.record("group did not open")
            return
        }
        let next = try SyncGroupManager.reset(
            layout: layout, from: group, identity: a.identity, keyStore: a.keyStore, now: time.now
        )
        await settle(a, b)

        time.advance()
        let context = ModelContext(a.container)
        let editedItem = try #require(context.fetch(FetchDescriptor<ClipboardItem>())
            .first { $0.blob?.decryptedText() == "edited" })
        editedItem.customTitle = "New title"
        try context.saveOrRollback()

        time.advance()
        let deletedID = try #require(try a.item("deleted")).id
        try await a.storage.deleteItems(ids: [deletedID], reason: .user)
        await settle(a)

        time.advance(by: 3600)
        try b.keyStore.saveSyncKey(next.group.key, vaultID: next.group.vault.vaultID, epoch: 2)
        await settle(b, a, b)

        #expect(try a.item("edited")?.customTitle == "New title")
        #expect(try a.texts() == ["edited"])
        #expect(try b.texts() == ["edited"])
    }

    @Test("a deletion made before Reset Sync still reaches a device that had not read it")
    func whenDeletedBeforeResetSync_thenPeerReceivesDeletionInNewEpoch() async throws {
        let (a, b) = try pair()
        try await b.copy("gone")
        await settle(b, a)
        #expect(try a.texts() == ["gone"])

        time.advance()
        let goneID = try #require(try a.item("gone")).id
        try await a.storage.deleteItems(ids: [goneID], reason: .user)
        await settle(a)

        guard case let .ready(group) = try SyncGroupManager.open(layout: layout, keyStore: a.keyStore) else {
            Issue.record("group did not open")
            return
        }
        let next = try SyncGroupManager.reset(
            layout: layout, from: group, identity: a.identity, keyStore: a.keyStore, now: time.now
        )
        try b.keyStore.saveSyncKey(next.group.key, vaultID: next.group.vault.vaultID, epoch: 2)
        await settle(a, b, a)

        #expect(try a.texts().isEmpty)
        #expect(try b.texts().isEmpty)
    }

    @Test("an epoch restamp interrupted right after marks reset resumes on the next launch")
    func whenEpochRestampIsInterrupted_thenNextLaunchResumesAndSendsHistory() async throws {
        let (a, b) = try pair()
        for n in 0..<120 {
            try await b.copy("clip \(n)")
        }
        await settle(b, a)
        #expect(try a.texts().count == 120)

        guard case let .ready(group) = try SyncGroupManager.open(layout: layout, keyStore: a.keyStore) else {
            Issue.record("group did not open")
            return
        }
        let next = try SyncGroupManager.reset(
            layout: layout, from: group, identity: a.identity, keyStore: a.keyStore, now: time.now
        )
        try b.keyStore.saveSyncKey(next.group.key, vaultID: next.group.vault.vaultID, epoch: 2)

        let hooked = HookedHighWater(b.highWater.load())
        let time = time
        let first = SyncFolderService(
            container: b.container, storage: b.storage, layout: layout, identity: b.identity,
            keyStore: b.keyStore, highWater: hooked, timing: .init(), includeSensitive: { false },
            isLocked: { false }, now: { time.now }
        )
        hooked.onSave = { saved in
            if saved.marks.isEmpty, saved.vaultFloor?.epoch == 2 {
                MainActor.assumeIsolated { first.stop() }
            }
        }
        time.advance()
        await first.syncNow()
        hooked.onSave = nil

        let second = SyncFolderService(
            container: b.container, storage: b.storage, layout: layout, identity: b.identity,
            keyStore: b.keyStore, highWater: hooked, timing: .init(), includeSensitive: { false },
            isLocked: { false }, now: { time.now }
        )
        for _ in 0..<4 {
            time.advance()
            await second.syncNow()
        }

        let c = try SyncSite(name: "mac-c", layout: layout, time: time)
        try c.keyStore.saveSyncKey(next.group.key, vaultID: next.group.vault.vaultID, epoch: 2)
        await settle(c)

        #expect(try c.texts().count == 120, "B's status is \(second.status)")
    }

    @Test("a leftover pre-reset segment sorting after an applied post-reset segment is skipped without stalling")
    func whenLeftoverOlderEpochSegmentFollowsAppliedCurrentEpochSegment_thenSyncContinues() async throws {
        let (a, b) = try pair()
        try await a.copy("before reset")
        await settle(a, b)

        let oldNames = SyncFolderService.segmentNames(in: layout.log(a.identity.deviceID))
        let oldSegmentName = try #require(oldNames.first)
        let oldSegmentData = try Data(contentsOf: layout.log(a.identity.deviceID)
            .appendingPathComponent(oldSegmentName))

        guard case let .ready(group) = try SyncGroupManager.open(layout: layout, keyStore: a.keyStore) else {
            Issue.record("group did not open")
            return
        }
        let next = try SyncGroupManager.reset(
            layout: layout, from: group, identity: a.identity, keyStore: a.keyStore, now: time.now
        )
        try b.keyStore.saveSyncKey(next.group.key, vaultID: next.group.vault.vaultID, epoch: 2)
        try await a.copy("first after reset")
        await settle(a, b)
        #expect(try b.texts().contains("first after reset"))

        // Re-plant an old epoch-1 segment with a filename that sorts AFTER the applied epoch-2 segment (simulating
        // iCloud leaving behind a higher-numbered pre-reset file after compaction/reset).
        let staleURL = layout.segment(a.identity.deviceID, first: 999_999, last: 999_999)
        try oldSegmentData.write(to: staleURL, options: .atomic)

        try await a.copy("second after reset")
        await settle(a, b)

        #expect(try b.texts().contains("second after reset"), "B's status is \(b.service.status)")
    }
}
