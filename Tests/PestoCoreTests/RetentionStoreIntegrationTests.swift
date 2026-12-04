// SPDX-License-Identifier: MIT
import Foundation
import SwiftData
import Synchronization
import Testing
@testable import PestoCore

private final class SpyLastItemStore: LastItemStoring {
    private let state = Mutex<[String]>([])
    var events: [String] {
        state.withLock { $0 }
    }

    func write(id _: UUID, preview _: String, type _: String, timestamp _: Date, sourceApp _: String?) {}
    func clear() {
        state.withLock { $0.append("clear") }
    }

    func clear(ifItemID id: UUID) {
        state.withLock { $0.append("clear \(id.uuidString)") }
    }
}

private struct PinningRetentionStore: RetentionStore {
    let service: StorageService
    let itemID: UUID

    func retentionSnapshot(expiringBefore now: Date) async throws -> RetentionSnapshot {
        let snapshot = try await service.retentionSnapshot(expiringBefore: now)
        _ = try await service.togglePinned(id: itemID)
        return snapshot
    }

    func applyRetention(at now: Date, choosing: @Sendable (RetentionSnapshot) -> [UUID]) async throws -> Int {
        _ = try await service.togglePinned(id: itemID)
        return try await service.applyRetention(at: now, choosing: choosing)
    }
}

@Suite("Retention against a real store")
struct RetentionStoreIntegrationTests {
    private func makeItem(
        pinned: Bool,
        expiresAt: Date? = nil,
        sequence: Int64,
        withBlob: Bool = false
    )
    -> ClipboardItem {
        let item = ClipboardItem(
            type: .text,
            previewText: "item \(sequence)",
            contentHash: "hash-\(sequence)",
            byteSize: 10,
            deviceID: "test",
            sequenceNumber: sequence,
            isPinned: pinned
        )
        item.expiresAt = expiresAt
        if withBlob {
            item.blob = ClipboardBlob(
                encryptedData: Data(repeating: 1, count: 32),
                nonceData: Data(repeating: 2, count: 12),
                mimeType: "public.utf8-plain-text"
            )
        }
        return item
    }

    @Test("an expired pinned item is never reported as expired")
    func whenPinnedItemPastTTL_thenNotExpired() async throws {
        let container = try ModelContainerSetup.makeInMemory()
        let context = ModelContext(container)
        let pinned = makeItem(pinned: true, expiresAt: .now - 60, sequence: 1)
        let loose = makeItem(pinned: false, expiresAt: .now - 60, sequence: 2)
        context.insert(pinned)
        context.insert(loose)
        try context.save()

        let expired = try await StorageService(modelContainer: container).retentionSnapshot(expiringBefore: .now)
            .expired

        #expect(expired == [loose.id])
    }

    @Test("an unpinned item with a TTL expiry inside a collection still expires")
    func whenCollectionItemPastTTL_thenExpired() async throws {
        let container = try ModelContainerSetup.makeInMemory()
        let context = ModelContext(container)
        let board = Pinboard(name: "Work", symbolName: "briefcase", colorHex: "#2F8B4C", sortOrder: 0)
        let inCollection = makeItem(pinned: false, expiresAt: .now - 60, sequence: 1)
        inCollection.collectionID = board.id
        context.insert(board)
        context.insert(inCollection)
        try context.save()

        let snapshot = try await StorageService(modelContainer: container).retentionSnapshot(expiringBefore: .now)
        #expect(snapshot.expired == [inCollection.id])
        #expect(snapshot.candidates.isEmpty)
    }

    @Test("a pin arriving before the retention sweep deletes anything protects a due clip")
    func whenPinnedDuringRetention_thenTheDueClipSurvives() async throws {
        let container = try ModelContainerSetup.makeInMemory()
        let context = ModelContext(container)
        let now = Date.now
        let due = makeItem(pinned: false, expiresAt: now - 60, sequence: 1)
        let id = due.id
        context.insert(due)
        try context.save()

        let service = StorageService(modelContainer: container, environment: .testing())
        let pruner = RetentionPruner(store: PinningRetentionStore(service: service, itemID: id))
        #expect(try await pruner.sweep(now: now) == 0)
        let items = try ModelContext(container).fetch(FetchDescriptor<ClipboardItem>())
        #expect(items.first { $0.id == id }?.isPinned == true)
    }

    @Test("a routine retention sweep leaves a clip marked to burn after paste")
    func whenTheBurnMarkerIsStored_thenTheTimedSweepLeavesIt() async throws {
        let container = try ModelContainerSetup.makeInMemory()
        let context = ModelContext(container)
        let burn = makeItem(pinned: false, expiresAt: .distantPast, sequence: 1)
        let due = makeItem(pinned: false, expiresAt: .now - 60, sequence: 2)
        context.insert(burn)
        context.insert(due)
        try context.save()

        let service = StorageService(modelContainer: container, environment: .testing())
        let snapshot = try await service.retentionSnapshot(expiringBefore: .now)
        #expect(snapshot.expired == [due.id])
    }

    @Test("deleting an item removes its blob row too")
    func whenItemDeleted_thenBlobCascades() async throws {
        let container = try ModelContainerSetup.makeInMemory()
        let context = ModelContext(container)
        let item = makeItem(pinned: false, sequence: 1, withBlob: true)
        context.insert(item)
        try context.save()

        let id = item.id
        _ = try await StorageRetentionStore(service: StorageService(modelContainer: container))
            .applyRetention(at: .now) { _ in [id] }

        let remaining = try ModelContext(container).fetchCount(FetchDescriptor<ClipboardBlob>())
        #expect(remaining == 0)
    }

    @Test("a sweep keeps pinned items through age, count and TTL")
    func whenSweeping_thenPinnedItemsSurvive() async throws {
        let container = try ModelContainerSetup.makeInMemory()
        let context = ModelContext(container)
        let old = Date.now - 90 * 86_400
        let pinned = makeItem(pinned: true, expiresAt: .now - 60, sequence: 1)
        pinned.timestamp = old
        let loose = makeItem(pinned: false, sequence: 2)
        loose.timestamp = old
        context.insert(pinned)
        context.insert(loose)
        try context.save()
        let pruner = RetentionPruner(
            store: StorageRetentionStore(service: StorageService(modelContainer: container)),
            policyProvider: { RetentionPolicy(maxAge: 30 * 86_400, maxItemCount: 1, maxTotalBytes: 1_000_000) }
        )

        try await pruner.sweep()

        let left = try ModelContext(container).fetch(FetchDescriptor<ClipboardItem>())
        #expect(left.map(\.id) == [pinned.id])
    }

    @Test(
        "a sweep that deletes an expired item clears its last-item file and leaves no tombstone"
    )
    func whenSweepDeletesExpiredItem_thenNoPlaintextLeftBehind() async throws {
        let container = try ModelContainerSetup.makeInMemory()
        let context = ModelContext(container)
        let expired = makeItem(pinned: false, expiresAt: .now - 60, sequence: 1, withBlob: true)
        context.insert(expired)
        try context.save()
        let spy = SpyLastItemStore()
        let service = StorageService(modelContainer: container, environment: .testing { $0.lastItemStore = spy })

        try await RetentionPruner(policy: .default, store: StorageRetentionStore(service: service)).sweep()

        #expect(spy.events.contains("clear \(expired.id.uuidString)"))
        #expect(try ModelContext(container).fetchCount(FetchDescriptor<DeletedItemTombstone>()) == 0)
    }
}
