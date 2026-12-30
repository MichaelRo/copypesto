// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation
import SwiftData
import Synchronization
import Testing
@testable import PestoCore

@Suite("One shared history for the shelf and the pinned window", .serialized)
@MainActor
struct HistoryStoreTests {
    private let container: ModelContainer
    private let service: StorageService

    init() async throws {
        container = try ModelContainerSetup.makeInMemory()
        service = StorageService(modelContainer: container)
    }

    private func ingest(_ text: String, at seconds: Double) async throws {
        try await service.ingest(PasteboardCapture(
            typeIdentifier: "public.utf8-plain-text", payload: Data(text.utf8), payloadString: text,
            timestamp: Date(timeIntervalSince1970: seconds),
            contentHash: SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
        ))
    }

    /// Holds the calling thread until `done` is true: main-thread work that does not yield while another context saves.
    private nonisolated static func hold(until done: borrowing Mutex<Bool>) {
        while !done.withLock({ $0 }) {
            Thread.sleep(forTimeInterval: 0.002)
        }
    }

    @Test(
        "a title another context saved reaches the search index, even when the save lands while the main thread is busy"
    )
    func whenAnotherContextRenamesWhileMainIsBusy_thenTheIndexHasTheNewTitle() async throws {
        try await ingest("rename me", at: 1000)
        let store = HistoryStore(container: container)
        store.setVisible(true)
        store.refresh()
        _ = store.searchIndex()
        let id = try #require(store.items.first?.id)
        #expect(store.item(for: id)?.customTitle == nil)
        let done = Mutex(false)
        let container = container
        let rename = Task.detached {
            let context = ModelContext(container)
            let item = try #require(context.fetch(FetchDescriptor<ClipboardItem>()).first)
            item.customTitle = "ZetaTitle"
            try context.saveOrRollback()
            done.withLock { $0 = true }
        }
        Self.hold(until: done)
        try await rename.value
        try await store.waitForRefresh()

        #expect(store.searchIndex()?.matching(HistoryCriteria(query: "zetatitle")) == [id])
        #expect(store.item(for: id)?.customTitle == "ZetaTitle")
    }

    @Test("a save that says nothing, from another container, does not make this store read its history again")
    func whenAnotherContainerSaves_thenTheStoreIgnoresIt() async throws {
        try await ingest("mine", at: 1000)
        let store = HistoryStore(container: container)
        store.setVisible(true)
        let fetches = store.fetchCount
        let elsewhere = try ModelContext(ModelContainerSetup.makeInMemory())

        NotificationCenter.default.post(name: ModelContext.didSave, object: elsewhere)
        try await Task.sleep(for: .milliseconds(250))

        #expect(store.fetchCount == fetches, "a save elsewhere in the process made this store read its history")
    }

    @Test("a save that says nothing, from this container, still makes the store read its history again")
    func whenItsOwnContainerSavesWithoutDetail_thenTheStoreRefetches() async throws {
        try await ingest("mine", at: 1000)
        let store = HistoryStore(container: container)
        store.setVisible(true)
        let fetches = store.fetchCount

        NotificationCenter.default.post(name: ModelContext.didSave, object: ModelContext(container))
        try await store.waitForRefresh()

        #expect(store.fetchCount == fetches + 1)
    }

    @Test("a refresh still waiting out its debounce is dropped when the surfaces hide")
    func whenHiddenBeforeTheDebounce_thenNothingIsFetched() async throws {
        let store = HistoryStore(container: container)
        store.setVisible(true)
        let before = store.fetchCount

        try await ingest("late", at: 3000)
        await Task.yield()
        store.setVisible(false)
        try await Task.sleep(for: .milliseconds(250))

        #expect(store.fetchCount == before)
    }

    @Test("showing a surface loads the history, newest first")
    func whenShown_thenItemsLoad() async throws {
        try await ingest("old", at: 1000)
        try await ingest("new", at: 2000)
        let store = HistoryStore(container: container)

        store.setVisible(true)

        #expect(store.items.map(\.displayPreviewText) == ["new", "old"])
    }

    @Test("while a surface is visible a copy appears, and a delete disappears, without anyone asking")
    func whenVisible_thenSavesAreFollowed() async throws {
        try await ingest("first", at: 1000)
        let store = HistoryStore(container: container)
        store.setVisible(true)

        try await ingest("second", at: 2000)
        try await store.waitForRefresh()
        #expect(store.items.count == 2)

        _ = try await service.deleteItems(ids: [store.items[0].id], reason: .user)
        try await store.waitForRefresh()
        #expect(store.items.map(\.displayPreviewText) == ["first"])
    }

    @Test("while hidden copies are queued without updating items or revision, then applied on show without a fetch")
    func whenHidden_thenCopiesAreFollowedWithoutAFetch() async throws {
        try await ingest("first", at: 1000)
        let store = HistoryStore(container: container)
        store.setVisible(true)
        store.setVisible(false)
        let fetchesWhileShown = store.fetchCount
        let revisionWhileHidden = store.revision

        try await ingest("second", at: 2000)
        try await store.waitForRefresh()
        #expect(store.fetchCount == fetchesWhileShown, "a hidden store fetched")
        #expect(store.revision == revisionWhileHidden, "a hidden store published changes while hidden")
        #expect(store.items.count == 1)

        store.setVisible(true)
        #expect(store.fetchCount == fetchesWhileShown, "showing it read the whole history again")
        #expect(store.items.map(\.displayPreviewText) == ["second", "first"])
    }

    @Test("while hidden, more than 200 copies drop the queue and fall back to a single refresh on show")
    func whenHiddenAndMoreThan200CopiesArrive_thenFallsBackToSingleRefreshOnShow() async throws {
        try await ingest("seed", at: 500)
        let store = HistoryStore(container: container)
        store.setVisible(true)
        store.setVisible(false)
        let fetchesBefore = store.fetchCount
        let revisionBefore = store.revision

        for index in 1...205 {
            try await ingest("clip-\(index)", at: Double(1000 + index))
        }
        try await store.waitForRefresh()
        #expect(store.fetchCount == fetchesBefore)
        #expect(store.revision == revisionBefore)

        store.setVisible(true)
        #expect(store.fetchCount == fetchesBefore + 1)
        #expect(store.items.count == 206)
    }

    @Test("while hidden, a clip inserted then deleted coalesces without a fetch on show")
    func whenHiddenAndClipInsertedThenDeleted_thenCoalescesWithoutFetch() async throws {
        try await ingest("kept", at: 1000)
        let store = HistoryStore(container: container)
        store.setVisible(true)
        store.setVisible(false)
        let fetchesBefore = store.fetchCount

        try await ingest("ephemeral", at: 2000)
        try await store.waitForRefresh()
        let ephemeralID = try container.mainContext.fetch(
            FetchDescriptor<ClipboardItem>(sortBy: [SortDescriptor(\.timestamp, order: .reverse)])
        ).first?.id
        let id = try #require(ephemeralID)
        _ = try await service.deleteItems(ids: [id], reason: .user)
        try await store.waitForRefresh()

        store.setVisible(true)
        #expect(store.fetchCount == fetchesBefore)
        #expect(store.items.map(\.displayPreviewText) == ["kept"])
    }

    @Test("while hidden, a pinboard change refreshes pinboards on show")
    func whenHiddenAndPinboardChanges_thenRefreshesPinboardsOnShow() async throws {
        try await ingest("first", at: 1000)
        let store = HistoryStore(container: container)
        store.setVisible(true)
        store.setVisible(false)
        let initialCount = store.pinboards.count

        container.mainContext.insert(Pinboard(name: "Work", symbolName: "folder", colorHex: "#2D7D46", sortOrder: 0))
        try container.mainContext.save()
        try await store.waitForRefresh()
        #expect(store.pinboards.count == initialCount)

        store.setVisible(true)
        #expect(store.pinboards.map(\.name) == ["Work"])
    }

    @Test("trim while hidden clears any pending queue so the next show reloads cleanly")
    func whenTrimmedWhileHidden_thenPendingQueueCleared() async throws {
        try await ingest("first", at: 1000)
        let store = HistoryStore(container: container)
        store.setVisible(true)
        store.setVisible(false)

        try await ingest("second", at: 2000)
        try await store.waitForRefresh()
        store.trim()

        let fetchesAfterTrim = store.fetchCount
        store.setVisible(true)
        #expect(store.fetchCount == fetchesAfterTrim + 1)
        #expect(store.items.map(\.displayPreviewText) == ["second", "first"])
    }

    @Test("a store that was never shown loads on prefetch, and then follows saves")
    func whenPrefetched_thenLoadedBeforeTheFirstShow() async throws {
        try await ingest("first", at: 1000)
        let store = HistoryStore(container: container)
        #expect(store.items.isEmpty)

        store.prefetch()
        #expect(store.items.count == 1)
        let fetches = store.fetchCount
        store.prefetch()
        #expect(store.fetchCount == fetches, "a second prefetch read the history again")

        store.setVisible(true)
        #expect(store.fetchCount == fetches, "the first show read it again")
    }

    @Test("under memory pressure the store lets go of the history, and the next show loads it again")
    func whenTrimmed_thenTheNextShowReloads() async throws {
        try await ingest("only", at: 1000)
        let store = HistoryStore(container: container)
        store.setVisible(true)
        store.setVisible(false)
        let fetches = store.fetchCount

        store.trim()
        #expect(store.items.isEmpty)
        #expect(store.hasSearchText == false)

        store.setVisible(true)
        #expect(store.fetchCount == fetches + 1)
        #expect(store.items.count == 1)
    }

    @Test("showing again with nothing saved in between does not fetch again")
    func whenNothingChanged_thenNoRefetch() async throws {
        try await ingest("only", at: 1000)
        let store = HistoryStore(container: container)
        store.setVisible(true)
        store.setVisible(false)
        let before = store.fetchCount

        store.setVisible(true)

        #expect(store.fetchCount == before)
    }

    // MARK: - Incremental updates and the search index

    private func settle() async throws {
        try await Task.sleep(for: .milliseconds(250))
    }

    @Test("a copy appears at the front without reading the whole history again")
    func whenCopied_thenInsertedWithoutRefetch() async throws {
        try await ingest("first", at: 1000)
        let store = HistoryStore(container: container)
        store.setVisible(true)
        let fetches = store.fetchCount

        try await ingest("second", at: 2000)
        try await settle()

        #expect(store.items.map(\.displayPreviewText) == ["second", "first"])
        #expect(store.fetchCount == fetches, "a copy refetched the history")
    }

    @Test("a re-copied clip moves to the front and a deleted one goes, both without a refetch")
    func whenRecopiedAndDeleted_thenFollowedWithoutRefetch() async throws {
        try await ingest("older", at: 1000)
        try await ingest("newer", at: 2000)
        let store = HistoryStore(container: container)
        store.setVisible(true)
        let fetches = store.fetchCount

        try await ingest("older", at: 3000)
        try await settle()
        #expect(store.items.map(\.displayPreviewText) == ["older", "newer"])

        _ = try await service.deleteItems(ids: [store.items[0].id], reason: .user)
        try await settle()
        #expect(store.items.map(\.displayPreviewText) == ["newer"])
        #expect(store.fetchCount == fetches)
    }

    @Test("the search index follows the history and finds what was just copied")
    func whenCopied_thenIndexFindsIt() async throws {
        try await ingest("alpha", at: 1000)
        let store = HistoryStore(container: container)
        store.setVisible(true)
        try await ingest("beta gamma", at: 2000)
        try await settle()

        let index = try #require(store.searchIndex())
        let found = index.matching(HistoryCriteria(query: "gamma"))
        #expect(found.compactMap { store.item(for: $0)?.displayPreviewText } == ["beta gamma"])
    }

    @Test("locking drops the searchable text and the next search rebuilds it")
    func whenLocked_thenTextIsDroppedAndRebuilt() async throws {
        try await ingest("secret plan", at: 1000)
        let store = HistoryStore(container: container)
        store.setVisible(true)
        #expect(try #require(store.searchIndex()).hasSearchText)

        store.dropSearchText()
        #expect(store.hasSearchText == false)

        let rebuilt = try #require(store.searchIndex())
        #expect(rebuilt.hasSearchText)
        #expect(rebuilt.matching(HistoryCriteria(query: "secret")).count == 1)
    }

    @Test("a clip edited in the shelf is searchable by its new title straight away")
    func whenTitleEdited_thenRowRefreshed() async throws {
        try await ingest("plain", at: 1000)
        let store = HistoryStore(container: container)
        store.setVisible(true)
        let item = try #require(store.items.first)

        item.customTitle = "Quarterly report"
        store.refreshRow(for: item)

        let index = try #require(store.searchIndex())
        #expect(index.matching(HistoryCriteria(query: "quarterly")) == [item.id])
    }

    @Test("refreshRow bumps structuralRevision when a clip's collection changes")
    func whenCollectionChangedInRefreshRow_thenStructuralRevisionAdvances() async throws {
        try await ingest("plain", at: 1000)
        let store = HistoryStore(container: container)
        store.setVisible(true)
        _ = store.searchIndex()
        let item = try #require(store.items.first)
        let before = store.structuralRevision

        item.collectionID = UUID()
        store.refreshRow(for: item)

        #expect(store.structuralRevision == before &+ 1)
    }

    @Test("dropping the caller's container reference does not orphan the store's context")
    func whenCallerDropsContainer_thenStoreStaysValid() throws {
        let store: HistoryStore
        do {
            let scoped = try ModelContainerSetup.makeInMemory()
            scoped.mainContext.insert(ClipboardItem(
                type: .text, previewText: "kept", contentHash: "h-kept", byteSize: 4,
                deviceID: "d", sequenceNumber: 1
            ))
            try scoped.mainContext.save()
            store = HistoryStore(container: scoped)
        }
        store.setVisible(true)
        store.refresh()
        #expect(store.items.map(\.displayPreviewText) == ["kept"])
    }

    @Test("a save notification without a ModelContext never feeds foreign IDs into apply")
    func whenSaveNotificationHasNoModelContext_thenStoreIgnoresIt() async throws {
        try await ingest("mine", at: 1000)
        let store = HistoryStore(container: container)
        store.setVisible(true)
        let foreignContainer = try ModelContainerSetup.makeInMemory()
        let foreignItem = ClipboardItem(
            type: .text, previewText: "foreign", contentHash: "h-foreign", byteSize: 7,
            deviceID: "d", sequenceNumber: 1
        )
        foreignContainer.mainContext.insert(foreignItem)
        try foreignContainer.mainContext.save()
        let fetches = store.fetchCount

        NotificationCenter.default.post(
            name: ModelContext.didSave,
            object: nil,
            userInfo: [ModelContext.NotificationKey.insertedIdentifiers.rawValue: [foreignItem.persistentModelID]]
        )
        try await Task.sleep(for: .milliseconds(150))

        #expect(store.fetchCount == fetches)
        #expect(store.items.map(\.displayPreviewText) == ["mine"])
    }

    @Test("saves inside a sync batch coalesce into a single UI revision update when the batch ends")
    func whenSavesOccurInsideSyncBatch_thenRevisionUpdatesOnceAtEnd() async throws {
        try await ingest("initial", at: 1000)
        let store = HistoryStore(container: container)
        store.setVisible(true)
        let startRevision = store.revision

        NotificationCenter.default.post(name: SyncJournal.syncBatchDidBeginNotification, object: container)
        try await ingest("first", at: 2000)
        try await ingest("second", at: 3000)
        try await ingest("third", at: 4000)
        try await settle()

        #expect(store.revision == startRevision, "visible store must defer updates until sync batch ends")

        NotificationCenter.default.post(name: SyncJournal.syncBatchDidEndNotification, object: container)
        #expect(store.revision == startRevision + 1)
        #expect(store.items.map(\.displayPreviewText) == ["third", "second", "first", "initial"])
    }

    @Test("async save notifications that arrive after syncBatchDidEndNotification still coalesce into one revision")
    func whenBatchEndsBeforeAsyncSavesDrain_thenStillCoalescesIntoOneRevision() async throws {
        try await ingest("initial", at: 1000)
        let store = HistoryStore(container: container)
        store.setVisible(true)
        let startRevision = store.revision

        NotificationCenter.default.post(name: SyncJournal.syncBatchDidBeginNotification, object: container)
        try await ingest("first", at: 2000)
        try await ingest("second", at: 3000)
        try await ingest("third", at: 4000)
        // Post end immediately before async ModelSaveObserver MainActor tasks have drained.
        NotificationCenter.default.post(name: SyncJournal.syncBatchDidEndNotification, object: container)
        try await settle()

        #expect(store.revision == startRevision + 1)
        #expect(store.items.map(\.displayPreviewText) == ["third", "second", "first", "initial"])
    }

    @Test("memory pressure while visible preserves loaded items and only drops search text")
    func whenMemoryPressureFiresWhileVisible_thenItemsStayLoadedAndSearchTextDrops() async throws {
        try await ingest("visible clip survives pressure", at: 1000)
        let store = HistoryStore(container: container)
        store.setVisible(true)
        _ = store.searchIndex()
        #expect(store.items.count == 1)
        #expect(store.hasSearchText)

        store.handleMemoryPressure()
        #expect(store.items.count == 1)
        #expect(!store.hasSearchText)

        store.setVisible(false)
        store.handleMemoryPressure()
        #expect(store.items.isEmpty)
    }

    @Test("catchUpIfNeeded rebuilds search text even when pending hidden saves also apply")
    func whenSearchTextDroppedAndPendingSaveArrives_thenCatchUpRebuildsIndex() async throws {
        try await ingest("first clip", at: 1000)
        let store = HistoryStore(container: container)
        store.setVisible(true)
        _ = store.searchIndex()
        store.setVisible(false)
        store.dropSearchText()
        #expect(!store.hasSearchText)

        try await ingest("second clip", at: 2000)
        try await store.waitForRefresh()

        store.setVisible(true)
        try await store.waitForRefresh()
        #expect(store.items.count == 2)
        for _ in 0..<50 where !store.hasSearchText {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(store.hasSearchText)
    }
}

@Suite("HistoryStore media revision")
@MainActor
struct HistoryStoreMediaRevisionTests {
    @Test("mediaRevision advances on analysisPending and byteSize updates, and stays flat on metadata-only saves")
    func whenMediaStateChanges_thenMediaRevisionAdvancesWithoutBumpingStructuralRevision() async throws {
        let container = try ModelContainerSetup.makeInMemory()
        let context = ModelContext(container)
        let image = ClipboardItem(
            type: .image,
            previewText: "Image",
            contentHash: "h-img-media",
            byteSize: 120,
            deviceID: "d",
            sequenceNumber: 1
        )
        image.analysisPending = true
        let link = ClipboardItem(
            type: .url,
            previewText: "https://example.com",
            contentHash: "h-url-media",
            byteSize: 19,
            deviceID: "d",
            sequenceNumber: 2
        )
        context.insert(image)
        context.insert(link)
        try context.save()

        let store = HistoryStore(container: container)
        store.setVisible(true)
        _ = store.searchIndex()

        let startMedia = store.mediaRevision
        let startStructural = store.structuralRevision

        // 1. Metadata-only save (link title) must NOT bump mediaRevision or structuralRevision.
        let linkID = link.id
        let bg1 = ModelContext(container)
        let fetchedLink = try #require(
            bg1.fetch(FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.id == linkID })).first
        )
        fetchedLink.ogTitle = "Example Domain"
        try bg1.save()
        try await store.waitForRefresh()

        #expect(store.mediaRevision == startMedia)
        #expect(store.structuralRevision == startStructural)

        // 2. Background media analysis finishes (analysisPending: true -> false) -> mediaRevision advances.
        let imageID = image.id
        let bg2 = ModelContext(container)
        let fetchedImage = try #require(
            bg2.fetch(FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.id == imageID })).first
        )
        fetchedImage.analysisPending = false
        try bg2.save()
        try await store.waitForRefresh()

        #expect(store.mediaRevision == startMedia &+ 1)
        #expect(store.structuralRevision == startStructural)

        // 3. Background GIF upgrade updates byteSize -> mediaRevision advances again.
        let bg3 = ModelContext(container)
        let upgradedImage = try #require(
            bg3.fetch(FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.id == imageID })).first
        )
        upgradedImage.byteSize = 48_000
        try bg3.save()
        try await store.waitForRefresh()

        #expect(store.mediaRevision == startMedia &+ 2)
        #expect(store.structuralRevision == startStructural)
    }

    @Test("rapid visibility toggles and refreshes never let a cancelled hydration clobber the newer one")
    func whenRapidRefreshAndHideCycle_thenCancelledHydrationDoesNotClobberState() async throws {
        let container = try ModelContainerSetup.makeInMemory()
        let context = ModelContext(container)
        for index in 0..<220 {
            let item = ClipboardItem(
                type: .text,
                previewText: "clip-\(index)",
                contentHash: "hash-hydration-\(index)",
                byteSize: 8,
                deviceID: "d",
                sequenceNumber: Int64(index + 1)
            )
            item.timestamp = Date(timeIntervalSince1970: Double(1000 + index))
            context.insert(item)
        }
        try context.save()

        let store = HistoryStore(container: container)
        store.setVisible(true)
        store.setVisible(false)
        store.setVisible(true)
        store.refresh()

        let deadline = ContinuousClock.now + .seconds(5)
        while store.items.count < 220, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(store.items.count == 220)
    }
}
