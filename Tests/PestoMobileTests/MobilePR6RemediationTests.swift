// SPDX-License-Identifier: MIT
import Foundation
import SwiftData
import SwiftUI
import Testing
@testable import PestoCore
@testable import PestoMobile

@Suite("PR 6 iOS QA, UX, and Waves 1-2 performance remediations", .serialized)
@MainActor
struct MobilePR6RemediationTests {
    @Test("short 1-2 line code clips soft-wrap up to maxLines while multi-line code stays single-line per line (M9)")
    func whenCodeClipHasFewLines_thenSoftWrapsUpToMaxLines() {
        #expect(MobileCodeSpecimenView.perLineLimit(lineCount: 1, maxLines: 5) == 5)
        #expect(MobileCodeSpecimenView.perLineLimit(lineCount: 2, maxLines: 5) == 2)
        #expect(MobileCodeSpecimenView.perLineLimit(lineCount: 2, maxLines: 1) == 1)
        #expect(MobileCodeSpecimenView.perLineLimit(lineCount: 3, maxLines: 5) == 1)
        #expect(MobileCodeSpecimenView.perLineLimit(lineCount: 8, maxLines: 5) == 1)
    }

    @Test("iPad accessibility single-column cards are height-capped so wide screens avoid blank voids (M10)")
    func whenAccessibilityCardIsWide_thenCompactHeightIsCapped() throws {
        let wideHeight = try #require(CardMetrics.compactLibraryHeight(width: 650, typeSize: .accessibility5))
        #expect(wideHeight < CardGridLayout.cardHeight(forWidth: 650))
        #expect(wideHeight <= 420)
        #expect(CardMetrics.compactLibraryHeight(width: 650, typeSize: .xLarge) == nil)
    }

    @Test("MarketingSeed installs cleanly on iOS with source color backfill and Dinner invite pinned (M10)")
    func whenMarketingSeedInstallsOnIOS_thenSucceedsWithDinnerInvitePinned() async throws {
        let schema = Schema([ClipboardItem.self, ClipboardBlob.self, Pinboard.self])
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("marketing-pr6-\(UUID())")
        defer { try? FileManager.default.removeItem(at: directory) }
        // Keep the default iOS SourceApps.resolver() (no macOS NSWorkspace) to verify the M10 backfill path.
        let storage = StorageService(modelContainer: container, environment: .testing {
            $0.linkPreviews = LinkPreviewImageStore(directory: directory)
        })
        _ = try await MarketingSeed.install(opening: .web, container: container, service: storage)

        let context = ModelContext(container)
        let items = try context.fetch(FetchDescriptor<ClipboardItem>())
        #expect(!items.isEmpty)
        let sourced = items.filter { $0.sourceBundleID != nil }
        #expect(!sourced.isEmpty)
        #expect(sourced.allSatisfy { $0.sourceDominantColorHex != nil && $0.sourceDominantColorHex != "#888888" })
        #expect(sourced
            .allSatisfy { $0.sourceAppName != nil && $0.sourceAppName != SourceAppRecord.unknownDisplayName })
        let dinner = try #require(items.first(where: { $0.customTitle == "Dinner invite" }))
        #expect(dinner.isPinned)
    }

    @Test("CardMedia cache caps stay within the 48 MB iOS media budget (P0-1)")
    func whenCardMediaLimitsChecked_thenStayWithinBudget() {
        #expect(CardMedia.animationCacheByteLimit == 10 * 1024 * 1024)
        #expect(CardMedia.linkStillCacheByteLimit == 6 * 1024 * 1024)
    }

    @Test("ScrollDecodeLimiter pauses cache-miss acquires above 3000 pt/s and resumes on settle or cancel (P0-1)")
    func whenScrollVelocityExceedsThreshold_thenLimiterPausesAndResumes() async {
        let limiter = ScrollDecodeLimiter(settleDelay: .seconds(5))
        await limiter.updateScrolling(true)
        #expect(await limiter.currentLimit == 2)

        await limiter.updateScrollVelocity(3600)
        #expect(await limiter.currentLimit == 0)

        let waitingTask = Task { await limiter.acquire() }
        let cancelledTask = Task { await limiter.acquire() }
        await Task.yield()
        cancelledTask.cancel()
        #expect(await cancelledTask.value == false)

        await limiter.updateScrollVelocity(500)
        #expect(await limiter.currentLimit == 2)
        #expect(await waitingTask.value == true)
        limiter.releaseSoon()
    }

    @Test("ClipCard equality detects hoisted Appearance and ReorderContext changes (P0-1, P0-2)")
    func whenAppearanceOrReorderChanges_thenClipCardEqualityReflectsIt() {
        let item = ClipboardItem(
            timestamp: .now,
            type: .text,
            previewText: "hello",
            contentHash: "pr6-eq",
            byteSize: 5,
            deviceID: "d",
            sequenceNumber: 1
        )
        let baseAppearance = ClipCard.Appearance(themeRaw: "system", darkThemeRaw: "system", linkPreviews: true)
        let toggledPreviews = ClipCard.Appearance(themeRaw: "system", darkThemeRaw: "system", linkPreviews: false)
        let openingTaps = ClipCard.Appearance(
            themeRaw: "system", darkThemeRaw: "system", linkPreviews: true, tapAction: .open
        )
        #expect(baseAppearance != openingTaps, "a card on screen is drawn again when the tap setting changes")
        let collectionID = UUID()
        let neighborID = UUID()

        let base = ClipCard(
            item: item, width: 180, collections: [],
            appearance: baseAppearance,
            reorder: .init(collectionID: collectionID, earlierID: nil, laterID: neighborID)
        )
        let same = ClipCard(
            item: item, width: 180, collections: [],
            appearance: baseAppearance,
            reorder: .init(collectionID: collectionID, earlierID: nil, laterID: neighborID)
        )
        let changedAppearance = ClipCard(
            item: item, width: 180, collections: [],
            appearance: toggledPreviews,
            reorder: .init(collectionID: collectionID, earlierID: nil, laterID: neighborID)
        )
        let changedReorder = ClipCard(
            item: item, width: 180, collections: [],
            appearance: baseAppearance,
            reorder: .init(collectionID: collectionID, earlierID: neighborID, laterID: nil)
        )

        #expect(base == same)
        #expect(base != changedAppearance)
        #expect(base != changedReorder)
    }

    @Test("CollectionGridDropResolver resolves LTR and RTL targets and insertion sides in O(1) (P0-2)")
    func whenDropLocationResolved_thenLTRAndRTLMatchExpectedCards() {
        let ids = (0..<4).map { _ in UUID() }
        let cardWidth: CGFloat = 180
        let cardHeight: CGFloat = 162

        let ltrMetrics = CollectionGridDropResolver.GridMetrics(
            columns: 2, cardWidth: cardWidth, cardHeight: cardHeight, layoutDirection: .leftToRight
        )
        let rtlMetrics = CollectionGridDropResolver.GridMetrics(
            columns: 2, cardWidth: cardWidth, cardHeight: cardHeight, layoutDirection: .rightToLeft
        )

        let ltrLeading = CollectionGridDropResolver.target(
            at: CGPoint(x: 20, y: 40),
            ids: ids, metrics: ltrMetrics
        )
        #expect(ltrLeading == .init(itemID: ids[0], side: .before))

        let ltrSecondTrailing = CollectionGridDropResolver.target(
            at: CGPoint(x: cardWidth + CardGridLayout.spacing + 140, y: 40),
            ids: ids, metrics: ltrMetrics
        )
        #expect(ltrSecondTrailing == .init(itemID: ids[1], side: .after))

        // Under RTL, visual right edge is column 0 leading edge.
        let totalWidth = 2 * cardWidth + CardGridLayout.spacing
        let rtlFirstLeading = CollectionGridDropResolver.target(
            at: CGPoint(x: totalWidth - 20, y: 40),
            ids: ids, metrics: rtlMetrics
        )
        #expect(rtlFirstLeading == .init(itemID: ids[0], side: .before))

        let outOfBounds = CollectionGridDropResolver.target(
            at: CGPoint(x: 20, y: -10),
            ids: ids, metrics: ltrMetrics
        )
        #expect(outOfBounds == nil)
    }

    @Test("ReorderDropState increments hoverStepCount only on target or side changes (P0-2)")
    func whenReorderDropStateUpdates_thenIncrementsHoverOnlyOnChange() {
        let state = ReorderDropState()
        let first = UUID()
        let second = UUID()

        state.update(itemID: first, side: .before)
        #expect(state.hoverStepCount == 1)
        state.update(itemID: first, side: .before)
        #expect(state.hoverStepCount == 1)
        state.update(itemID: first, side: .after)
        #expect(state.hoverStepCount == 2)
        state.update(itemID: second, side: .before)
        #expect(state.hoverStepCount == 3)
        state.clear()
        #expect(state.targetItemID == nil)
        #expect(state.targetSide == nil)
        #expect(state.hoverStepCount == 3)
    }

    @Test("HistoryStore empty-query matching preserves searchIndex parity without forcing build (P1-5)")
    func whenQueryIsEmpty_thenHistoryStoreMatchingMatchesSearchIndex() throws {
        let schema = Schema([ClipboardItem.self, ClipboardBlob.self, Pinboard.self])
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = ModelContext(container)
        let boardID = UUID()
        let lockedBoardID = UUID()

        let now = Date.now
        let textItem = ClipboardItem(
            timestamp: now, type: .text, previewText: "alpha", contentHash: "h1", byteSize: 5,
            deviceID: "d", sequenceNumber: 1
        )
        textItem.isPinned = true
        let codeItem = ClipboardItem(
            timestamp: now, type: .code, previewText: "let x = 1", contentHash: "h2", byteSize: 9,
            deviceID: "d", sequenceNumber: 2
        )
        codeItem.collectionID = boardID
        let lockedItem = ClipboardItem(
            timestamp: now, type: .text, previewText: "secret", contentHash: "h3", byteSize: 6,
            deviceID: "d", sequenceNumber: 3
        )
        lockedItem.collectionID = lockedBoardID
        context.insert(textItem)
        context.insert(codeItem)
        context.insert(lockedItem)
        try context.save()

        let store = HistoryStore(container: container)
        store.refresh()

        let lock = CollectionLock(locked: [lockedBoardID])
        let allQuery = HistoryCriteria(query: "", collectionLock: lock)
        let pinnedQuery = HistoryCriteria(pinnedOnly: true, query: "", collectionLock: lock)
        let boardQuery = HistoryCriteria(collectionID: boardID, query: "", collectionLock: lock)

        let nonBlockingAll = try #require(store.matching(allQuery))
        let nonBlockingPinned = try #require(store.matching(pinnedQuery))
        let nonBlockingBoard = try #require(store.matching(boardQuery))

        let index = try #require(store.searchIndex())
        #expect(nonBlockingAll == index.matching(allQuery))
        #expect(nonBlockingPinned == index.matching(pinnedQuery))
        #expect(nonBlockingBoard == index.matching(boardQuery))
        #expect(!nonBlockingAll.contains(lockedItem.id))
    }

    @Test("HistoryStore.matching rebuilds search text after dropSearchText and matches HistoryIndex edge filters")
    func whenDropSearchTextOrEdgeFiltersApplied_thenHistoryStoreMatchingMatchesSearchIndex() throws {
        let schema = Schema([ClipboardItem.self, ClipboardBlob.self, Pinboard.self])
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = ModelContext(container)
        let now = Date.now

        let snippet = ClipboardItem(
            timestamp: now, type: .text, previewText: "hello {{date}}", contentHash: "s1", byteSize: 14,
            deviceID: "d", sequenceNumber: 1
        )
        snippet.isPinned = true
        let expired = ClipboardItem(
            timestamp: now.addingTimeInterval(-60), type: .text, previewText: "stale token", contentHash: "s2",
            byteSize: 11, deviceID: "d", sequenceNumber: 2
        )
        expired.expiresAt = now.addingTimeInterval(-10)
        let syncedNotRemote = ClipboardItem(
            timestamp: now.addingTimeInterval(-120), type: .text, sourceBundleID: "com.apple.Safari",
            previewText: "synced local", contentHash: "s3", byteSize: 12, deviceID: "d", sequenceNumber: 3
        )
        syncedNotRemote.syncOrigin = "other-mac"
        let fromNotes = ClipboardItem(
            timestamp: now.addingTimeInterval(-180), type: .text, sourceBundleID: "com.apple.Notes",
            previewText: "notes clip", contentHash: "s4", byteSize: 10, deviceID: "d", sequenceNumber: 4
        )
        context.insert(snippet)
        context.insert(expired)
        context.insert(syncedNotRemote)
        context.insert(fromNotes)
        try context.save()

        let store = HistoryStore(container: container)
        store.refresh()

        let pinnedQuery = HistoryCriteria(pinnedOnly: true, query: "")
        let noNowQuery = HistoryCriteria(query: "", now: nil)
        let remoteQuery = HistoryCriteria(searchActive: true, remoteOnly: true, query: "")
        let unionAppsQuery = HistoryCriteria(
            appBundleIDs: ["com.apple.Safari"], searchActive: true, sources: ["com.apple.Notes"], query: ""
        )

        let fastPinned = try #require(store.matching(pinnedQuery))
        let fastNoNow = try #require(store.matching(noNowQuery))
        let fastRemote = try #require(store.matching(remoteQuery))
        let fastUnionApps = try #require(store.matching(unionAppsQuery))

        let index = try #require(store.searchIndex())
        #expect(fastPinned == index.matching(pinnedQuery))
        #expect(!fastPinned.contains(snippet.id))
        #expect(fastNoNow == index.matching(noNowQuery))
        #expect(fastNoNow.contains(expired.id))
        #expect(fastRemote == index.matching(remoteQuery))
        #expect(!fastRemote.contains(syncedNotRemote.id))
        #expect(fastUnionApps == index.matching(unionAppsQuery))
        #expect(Set(fastUnionApps) == Set([syncedNotRemote.id, fromNotes.id]))

        // Memory pressure while visible drops search text while keeping `index != nil`; text search must recover.
        store.dropSearchText(cancelsHydration: false)
        #expect(!store.hasSearchText)
        let recovered = try #require(store.matching(HistoryCriteria(query: "notes")))
        #expect(recovered == [fromNotes.id])
        #expect(store.hasSearchText)
    }

    @Test("ScrollDecodeLimiter ignores velocity spikes while idle (P0-1)")
    func whenIdle_thenHighVelocitySpikeDoesNotPauseDecodes() async {
        let limiter = ScrollDecodeLimiter(settleDelay: .seconds(5))
        await limiter.updateScrollVelocity(6000)
        #expect(await limiter.currentLimit == 6)

        let tracker = ScrollDecodeLimiter.VelocityTracker()
        #expect(tracker.sample(offset: 0) == nil)
        #expect(tracker.sample(offset: 5000) == nil)
    }

    @Test("HistoryStore.matching and searchIndex return nil while History Lock is active (ADR 0003)")
    func whenHistoryLocked_thenMatchingAndSearchIndexRefuseToDecrypt() throws {
        let schema = Schema([ClipboardItem.self, ClipboardBlob.self, Pinboard.self])
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(isStoredInMemoryOnly: true))
        let context = ModelContext(container)
        let item = ClipboardItem(
            timestamp: .now, type: .text, previewText: "private clip", contentHash: "lock1", byteSize: 12,
            deviceID: "d", sequenceNumber: 1
        )
        context.insert(item)
        try context.save()

        var locked = false
        let store = HistoryStore(container: container, isHistoryLocked: { locked })
        store.refresh()
        #expect(store.matching(HistoryCriteria(query: "")) == [item.id])

        locked = true
        store.dropSearchText()
        #expect(store.matching(HistoryCriteria(query: "")) == nil)
        #expect(store.matching(HistoryCriteria(query: "private")) == nil)
        #expect(store.searchIndex() == nil)
        #expect(!store.hasSearchText)
    }

    @Test("First-launch welcome prediction suppresses bootstrap spinner while welcome is pending (UX-6)")
    func whenWelcomeNotShownYet_thenWillPresentWelcomeOnFirstLaunchIsTrue() {
        let defaults = ThrowawayDefaults.make()
        let state = MobileAppState(
            historyLock: MobileHistoryLock(
                authenticator: StubUserAuthenticator(available: true, grants: true),
                grace: AuthenticationGrace(),
                isEnabled: { defaults.value(for: Setting.biometricLockEnabled) }
            )
        )
        state.quickInsert = nil
        state.widget = nil

        #expect(state.willPresentWelcomeOnFirstLaunch(defaults: defaults, isLive: true))
        defaults.set(true, for: Setting.welcomeShown)
        #expect(!state.willPresentWelcomeOnFirstLaunch(defaults: defaults, isLive: true))
    }
}
