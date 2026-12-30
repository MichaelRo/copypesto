// SPDX-License-Identifier: MIT
import Foundation
import PestoCore
import SwiftData
import Testing
@testable import PestoMobile

@Suite("Wave 4 iOS smoothness, UX, preview & lock")
@MainActor
struct Wave4MobileTests {
    private static func makeTextClip(
        _ text: String,
        timestamp: Date = .now,
        hash: String = UUID().uuidString,
        seq: Int64 = 1,
        withBlob: Bool = false
    ) throws
    -> ClipboardItem {
        let item = ClipboardItem(
            timestamp: timestamp,
            type: .text,
            previewText: text,
            contentHash: hash,
            byteSize: text.utf8.count,
            deviceID: "dev",
            sequenceNumber: seq
        )
        if withBlob {
            let sealed = try BlobEncryption().encrypt(
                Data(text.utf8),
                associatedData: BlobEncryption.associatedData(itemID: item.id, field: .blob)
            )
            let blob = ClipboardBlob(
                encryptedData: sealed.ciphertext,
                nonceData: sealed.nonce,
                mimeType: "public.utf8-plain-text"
            )
            blob.aadBound = true
            blob.item = item
            item.blob = blob
        }
        return item
    }

    @Test("D7: brief background (< 120s) while scrolled down preserves scroll position without resorting")
    func whenReturnedUnder120SecondsWhileScrolledDown_thenDoesNotResort() {
        let model = LibraryModel()
        let startVersion = model.orderVersion
        let startScrollToken = model.scrollToTopRequest
        let t0 = Date(timeIntervalSinceReferenceDate: 1_000_000)

        model.isScrolledDown = true
        model.noteDidEnterBackground(at: t0)
        model.handleDidBecomeActive(at: t0.addingTimeInterval(45))

        #expect(model.orderVersion == startVersion)
        #expect(model.scrollToTopRequest == startScrollToken)
    }

    @Test("D7: long background (>= 120s) while scrolled down resorts and jumps back to top")
    func whenReturnedAfter120SecondsWhileScrolledDown_thenResortsAndScrollsToTop() {
        let model = LibraryModel()
        let startVersion = model.orderVersion
        let startScrollToken = model.scrollToTopRequest
        let t0 = Date(timeIntervalSinceReferenceDate: 1_000_000)

        model.isScrolledDown = true
        model.noteDidEnterBackground(at: t0)
        model.handleDidBecomeActive(at: t0.addingTimeInterval(120))

        #expect(model.orderVersion == startVersion + 1)
        #expect(model.scrollToTopRequest == startScrollToken + 1)
    }

    @Test("D7: brief background while already at top still resorts without forcing a top jump")
    func whenReturnedUnder120SecondsAtTop_thenResorts() {
        let model = LibraryModel()
        let startVersion = model.orderVersion
        let startScrollToken = model.scrollToTopRequest
        let t0 = Date(timeIntervalSinceReferenceDate: 1_000_000)

        model.isScrolledDown = false
        model.noteDidEnterBackground(at: t0)
        model.handleDidBecomeActive(at: t0.addingTimeInterval(10))

        #expect(model.orderVersion == startVersion + 1)
        #expect(model.scrollToTopRequest == startScrollToken)
    }

    @Test("D2-iOS: Select All unions across scopes instead of overwriting selection")
    func whenSelectingAllInSecondScope_thenPreservesEarlierSelection() {
        let model = LibraryModel()
        let first = UUID()
        let second = UUID()
        let third = UUID()
        model.beginSelection(with: first)
        model.selectAll([second, third])

        #expect(model.selectedClipIDs == [first, second, third])
    }

    @Test("D2-iOS: orderedSelection includes off-scope clips after visible ones in newest-first order")
    func whenOrderingSelectionAcrossScopes_thenVisibleComeFirstThenOffScopeNewestFirst() throws {
        let container = try ModelContainerSetup.makeInMemory()
        let context = container.mainContext
        let olderOffScope = try Self.makeTextClip(
            "older", timestamp: Date(timeIntervalSinceReferenceDate: 100), hash: "h1", seq: 1
        )
        let newerOffScope = try Self.makeTextClip(
            "newer", timestamp: Date(timeIntervalSinceReferenceDate: 200), hash: "h2", seq: 2
        )
        let visibleClip = try Self.makeTextClip(
            "visible", timestamp: Date(timeIntervalSinceReferenceDate: 50), hash: "h3", seq: 3
        )
        context.insert(olderOffScope)
        context.insert(newerOffScope)
        context.insert(visibleClip)
        try context.save()

        let store = HistoryStore(container: container)
        store.refresh()

        let ordered = MobileSelectionBar.orderedSelection(
            ids: [olderOffScope.id, newerOffScope.id, visibleClip.id],
            in: store,
            indexByID: [visibleClip.id: 0]
        )
        #expect(ordered.map(\.id) == [visibleClip.id, newerOffScope.id, olderOffScope.id])
    }

    @Test("D6-iOS: snippet suggestion ignores JQ expressions and nested JSON braces")
    func whenEvaluatingNoteSnippetSuggestion_thenIgnoresNonSnippetDoubleBraces() {
        #expect(MobileSnippetPlaceholders.suggestsSnippet(for: "Today is {{date}}"))
        #expect(MobileSnippetPlaceholders.suggestsSnippet(for: "Hi {name}"))
        #expect(!MobileSnippetPlaceholders.suggestsSnippet(for: "{{Function.JQ(.items)}}"))
        #expect(!MobileSnippetPlaceholders.suggestsSnippet(for: "{\"outer\":{\"inner\":1}}"))
    }

    @Test("D13-iOS: openFromPreview with forTyping focuses the editor on presentPendingDetailIfNeeded")
    func whenOpeningTextClipFromPreviewForTyping_thenSetsTextFocusRequest() {
        let model = LibraryModel()
        let id = UUID()
        model.preview(id)
        model.openFromPreview(id, forTyping: true)

        #expect(model.previewClipID == nil)
        model.presentPendingDetailIfNeeded()
        #expect(model.openClipID == id)
        #expect(model.textFocusRequest == id)
    }

    @Test("D3-iOS: moveToCollection inserts at top of custom-ordered collection")
    func whenMovingClipToCustomOrderedCollection_thenInsertsAtTop() throws {
        let container = try ModelContainerSetup.makeInMemory()
        let state = MobileAppState()
        state.boot(openers: .init(clips: { container }, inMemory: { container }))
        let context = container.mainContext
        let boardID = UUID()
        let existing = try Self.makeTextClip(
            "first", timestamp: Date(timeIntervalSinceReferenceDate: 100), hash: "e1", seq: 1
        )
        existing.collectionID = boardID
        existing.collectionOrder = 0
        let incoming = try Self.makeTextClip(
            "second", timestamp: Date(timeIntervalSinceReferenceDate: 200), hash: "e2", seq: 2
        )
        context.insert(existing)
        context.insert(incoming)
        try context.save()
        state.historyStore?.refresh()

        state.moveToCollection(incoming, collectionID: boardID)

        #expect(incoming.collectionID == boardID)
        #expect(incoming.collectionOrder != nil)
        if let incomingOrder = incoming.collectionOrder, let existingOrder = existing.collectionOrder {
            #expect(incomingOrder < existingOrder)
        }
    }

    @Test("I2: HistoryStore initialFetchLimit returns newest N first and hydrates full store when unlocked")
    func whenHistoryStoreHasInitialFetchLimit_thenPaintsTopNTailHydratesAfterYield() async throws {
        let container = try ModelContainerSetup.makeInMemory()
        let context = container.mainContext
        for index in 0..<15 {
            let item = try Self.makeTextClip(
                "clip \(index)",
                timestamp: Date(timeIntervalSinceReferenceDate: Double(index) * 10),
                hash: "hash-\(index)",
                seq: Int64(index + 1)
            )
            context.insert(item)
        }
        try context.save()

        let store = HistoryStore(container: container, initialFetchLimit: 5, isHistoryLocked: { false })
        store.setVisible(true)
        #expect(store.items.count == 5)
        #expect(store.items.first?.previewText == "clip 14")

        let deadline = ContinuousClock.now + .seconds(2)
        while store.items.count < 15, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(10))
        }
        #expect(store.items.count == 15)
    }

    @Test(
        "I2 security: HistoryStore initialFetchLimit publishes zero items on setVisible(true) and refresh() when locked"
    )
    func whenHistoryStoreIsLocked_thenInitialFetchPublishesNothing() throws {
        let container = try ModelContainerSetup.makeInMemory()
        let context = container.mainContext
        try context.insert(Self.makeTextClip("secret", hash: "sec-1", seq: 1))
        try context.save()

        let store = HistoryStore(container: container, initialFetchLimit: 5, isHistoryLocked: { true })
        store.setVisible(true)
        #expect(store.items.isEmpty)
        store.refresh()
        #expect(store.items.isEmpty)
        #expect(store.searchIndex() == nil)
    }

    @Test("I2: cancelling initial hydration on background still hydrates full history on next setVisible(true)")
    func whenInitialHydrationIsCancelledEarly_thenNextVisibleRecoversFullHistory() async throws {
        let container = try ModelContainerSetup.makeInMemory()
        let context = container.mainContext
        for index in 0..<12 {
            try context.insert(Self.makeTextClip(
                "clip \(index)",
                timestamp: Date(timeIntervalSinceReferenceDate: Double(index) * 10),
                hash: "rec-\(index)",
                seq: Int64(index + 1)
            ))
        }
        try context.save()

        let store = HistoryStore(container: container, initialFetchLimit: 5, isHistoryLocked: { false })
        store.setVisible(true)
        #expect(store.items.count == 5)
        // Simulate immediate backgrounding before the yielded hydration task executes.
        store.setVisible(false)
        store.setVisible(true)

        let deadline = ContinuousClock.now + .seconds(2)
        while store.items.count < 12, ContinuousClock.now < deadline {
            try? await Task.sleep(for: .milliseconds(10))
        }
        #expect(store.items.count == 12)
    }

    @Test("I3: WidgetSnapshot removing(collectionID:clipIDs:) strips clips outside top-8 and smart collections")
    func whenNarrowingWidgetSnapshot_thenStripsClipsCollectionsAndOrphanedAssets() {
        let keepID = UUID()
        let dropID = UUID()
        let overflowDropID = UUID()
        let lockedBoardID = UUID()
        let smartBoardID = UUID()
        let theme = WidgetSnapshot.Theme(
            lightGround: "#FFFFFF", darkGround: "#000000", lightAccent: "#008800", darkAccent: "#00AA00"
        )
        let keepClip = WidgetClip(
            id: keepID, kind: .text, text: "keep", date: .now, sourceBundleID: "com.keep.app"
        )
        let dropClip = WidgetClip(
            id: dropID, kind: .image, text: "drop", date: .now, sourceBundleID: "com.drop.app"
        )
        let overflowClip = WidgetClip(
            id: overflowDropID, kind: .text, text: "overflow", date: .now, sourceBundleID: "com.drop.app"
        )
        let snapshot = WidgetSnapshot(
            createdAt: .now,
            theme: theme,
            clips: [keepClip, dropClip, overflowClip],
            pinned: [dropClip, overflowClip],
            collections: [
                WidgetCollection(id: lockedBoardID, name: "Private", symbolName: "lock", colorHex: "#FF0000"),
                WidgetCollection(id: smartBoardID, name: "Smart", symbolName: "sparkles", colorHex: "#00FF00")
            ],
            collectionClipIDs: [lockedBoardID: [dropID], smartBoardID: [keepID, dropID, overflowDropID]],
            collectionClips: [],
            appIcons: ["com.keep.app": Data([1]), "com.drop.app": Data([2])],
            thumbnails: [dropID: Data([9, 9])]
        )

        let afterClipRemoval = snapshot.removing(clipIDs: [dropID])
        #expect(afterClipRemoval.clips.map(\.id) == [keepID, overflowDropID])
        #expect(afterClipRemoval.pinned.map(\.id) == [overflowDropID])
        #expect(afterClipRemoval.thumbnails[dropID] == nil)

        let afterCollectionRemoval = snapshot.removing(collectionID: lockedBoardID, clipIDs: [overflowDropID])
        #expect(afterCollectionRemoval.collections.map(\.id) == [smartBoardID])
        #expect(afterCollectionRemoval.collectionClipIDs[lockedBoardID] == nil)
        #expect(afterCollectionRemoval.collectionClipIDs[smartBoardID] == [keepID])
        #expect(afterCollectionRemoval.clips.map(\.id) == [keepID])
        #expect(afterCollectionRemoval.pinned.isEmpty)
        #expect(afterCollectionRemoval.appIcons["com.drop.app"] == nil)
        #expect(afterCollectionRemoval.appIcons["com.keep.app"] != nil)
    }

    @Test("D8-iOS: copyJoined bumps timestamps preserving selection order")
    func whenCopyingJoinedClips_thenBumpsTimestampsInSelectionOrder() throws {
        let container = try ModelContainerSetup.makeInMemory()
        let context = container.mainContext
        let first = try Self.makeTextClip(
            "alpha", timestamp: Date(timeIntervalSinceReferenceDate: 100), hash: "a1", seq: 1, withBlob: true
        )
        let second = try Self.makeTextClip(
            "beta", timestamp: Date(timeIntervalSinceReferenceDate: 200), hash: "b1", seq: 2, withBlob: true
        )
        context.insert(first)
        context.insert(second)
        try context.save()

        let now = Date(timeIntervalSinceReferenceDate: 5000)
        let state = MobileAppState(clock: { now })
        let copied = state.copyJoined([first, second])

        #expect(copied)
        #expect(first.timestamp == now)
        #expect(second.timestamp == now.addingTimeInterval(-0.001))
        #expect(first.timestamp > second.timestamp)
    }
}
