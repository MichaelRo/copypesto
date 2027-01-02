// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SwiftData
import SwiftUI
import Testing
@testable import Pesto

@Suite("The rail of a small history keeps its leading margin")
@MainActor
struct SmallShelfRailMarginTests {
    private struct Rail {
        let trigger: ShelfScrollTrigger
        let host: NSView
        let window: NSWindow
        let items: [ClipboardItem]
    }

    @Test(
        "When the shelf opens again and returns to its start, then the first card stands at the margin",
        arguments: [2, 12], [false, true]
    )
    func whenShelfReturnsToStart_thenFirstCardKeepsMargin(itemCount: Int, isRTL: Bool) async throws {
        let rail = try makeRail(itemCount: itemCount, isRTL: isRTL)
        defer { rail.window.close() }
        try await settle(rail)
        let first = try #require(firstCardInset(rail, isRTL: isRTL))

        rail.trigger.scrollToStart(firstItemID: rail.items[0].id)
        try await settle(rail)

        #expect(firstCardInset(rail, isRTL: isRTL) == first)
        #expect(abs(first - CardMenuAnchor.leadingMargin) <= 3)
        #expect(abs(rail.trigger.scrollOffsetX) < 1)
    }

    @Test(
        "When the last card was focused and the shelf returns to its start, then the margin is back",
        arguments: [false, true]
    )
    func whenScrolledToLastCardAndBack_thenFirstCardKeepsMargin(isRTL: Bool) async throws {
        let rail = try makeRail(itemCount: 12, isRTL: isRTL)
        defer { rail.window.close() }
        try await settle(rail)
        let last = try #require(rail.items.last)

        rail.trigger.request = ShelfScrollRequest(id: last.id, animated: false)
        let farthest = 2 * CardMenuAnchor.leadingMargin + 12 * cardSize.width + 11 * CardMenuAnchor.cardSpacing
            - rail.host.bounds.width
        #expect(await isScrolled(rail, to: farthest))

        rail.trigger.scrollToStart(firstItemID: rail.items[0].id)
        #expect(await isScrolled(rail, to: 0))
        try await settle(rail)
        #expect(try abs(#require(firstCardInset(rail, isRTL: isRTL)) - CardMenuAnchor.leadingMargin) <= 3)
    }

    // MARK: - Helpers

    private let cardSize = CGSize(width: 200, height: 180)

    /// Lets SwiftUI answer the change and lay out.
    private func settle(_ rail: Rail) async throws {
        for _ in 0..<12 {
            rail.host.layoutSubtreeIfNeeded()
            try await Task.sleep(for: .milliseconds(15))
        }
    }

    private func isScrolled(_ rail: Rail, to offset: CGFloat) async -> Bool {
        await PollUntil.holds(timeout: .seconds(5), interval: .milliseconds(15)) {
            rail.host.layoutSubtreeIfNeeded()
            return abs(rail.trigger.scrollOffsetX - offset) < 1
        }
    }

    /// How far the first drawn column of a card is from the leading edge, in points.
    private func firstCardInset(_ rail: Rail, isRTL: Bool) -> CGFloat? {
        guard let bitmap = rail.host.bitmapImageRepForCachingDisplay(in: rail.host.bounds) else { return nil }
        rail.host.cacheDisplay(in: rail.host.bounds, to: bitmap)
        let scale = CGFloat(bitmap.pixelsWide) / rail.host.bounds.width, row = bitmap.pixelsHigh / 2
        for step in 0..<bitmap.pixelsWide {
            let column = isRTL ? bitmap.pixelsWide - 1 - step : step
            if let color = bitmap.colorAt(x: column, y: row),
               color.alphaComponent > 0.5 { return CGFloat(step) / scale }
        }
        return nil
    }

    private func makeRail(itemCount: Int, isRTL: Bool) throws -> Rail {
        let container = try ModelContainerSetup.makeInMemory()
        let context = ModelContext(container)
        let items = (0..<itemCount).map { index -> ClipboardItem in
            let item = ClipboardItem(
                type: .text, sourceAppName: "Notes", previewText: "Clip \(index)", contentHash: "hash-\(index)",
                byteSize: 8, deviceID: "dev", sequenceNumber: Int64(index)
            )
            context.insert(item)
            return item
        }
        let shared = makeSharedContext(appState: AppState(), modelContext: context)
        let trigger = ShelfScrollTrigger()
        let rail = ShelfRailHostView(
            trigger: trigger, usesPooledRail: false, items: items, totalCount: itemCount, isHidden: false,
            isHostVisible: true, isHistoryLocked: false, isPrivacyBlurred: false, cardSize: cardSize, isRTL: isRTL,
            selection: GridSelection(), flashedID: nil, suggestedID: nil, revealedCoverIDs: [], revealedSecretIDs: [],
            shouldAnimateDiff: false, visualRevision: 1, listingVersion: 1, isFilterPending: false,
            syncValues: makeSyncValues(shared, count: itemCount, isRTL: isRTL), shared: shared,
            modelContainer: container, onLiveScrollChanged: { _ in }, onDiscreteScroll: {}, onPointerMoved: { _ in },
            onNeedsMoreItems: {}, buildBackgroundMenu: { nil }
        )
        .environment(\.layoutDirection, isRTL ? .rightToLeft : .leftToRight)
        .modelContainer(container)
        let host = SafeHostingView(pesto: rail)
        let frame = NSRect(x: 0, y: 0, width: 900, height: cardSize.height + ShelfHeight.liftRoom)
        let window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        return Rail(trigger: trigger, host: host, window: window, items: items)
    }

    private func makeSyncValues(_ shared: ShelfCardSharedContext, count: Int, isRTL: Bool)
    -> ShelfCardSharedContext.SyncValues {
        ShelfCardSharedContext.SyncValues(
            appState: shared.appState, shelfActions: shared.shelfActions, modelContext: shared.modelContext,
            cardActions: shared.cardActions, clipEditor: shared.clipEditor, showRequest: nil, hideSecretsGeneration: 0,
            unavailableHotkeySlots: [], previewsAllowed: true, canRevealHidden: false, inCollection: false,
            cardDimensions: cardSize, isLight: true, rowContext: shared.rowContext, displayedCount: count,
            layoutDirection: isRTL ? .rightToLeft : .leftToRight, differentiateWithoutColorOverride: nil,
            reduceTransparencyOverride: nil, copyOnly: false, pasteImmediately: false,
            onReorderItem: { _, _, _ in }, onReorderAccessibilityMove: { _, _ in }
        )
    }

    private func makeSharedContext(appState: AppState, modelContext: ModelContext) -> ShelfCardSharedContext {
        ShelfCardSharedContext(
            appState: appState, shelfActions: appState.asShelfActions, modelContext: modelContext,
            focusState: ShelfFocusState(), focusAnchor: CardMenuAnchor(), scrollState: ShelfScrollState(),
            cardInsertion: CardInsertionModel(), dragCoordinator: CardDragCoordinator(), cardActions: CardActions(),
            clipEditor: ClipEditor(
                context: modelContext, historyStore: nil, report: { _, _ in }, didEdit: {},
                undoHistory: appState.undoHistory, learnedRules: nil, isLocked: { false }
            ),
            rowContext: GridView.CardRowContext(
                collections: [], showsFirstCopyTime: false, isBlurred: false, detailSuppressed: false,
                cardSettings: .current(), acceptsReorderDrop: false
            ),
            onReorderItem: { _, _, _ in }, onReorderAccessibilityMove: { _, _ in }
        )
    }
}
