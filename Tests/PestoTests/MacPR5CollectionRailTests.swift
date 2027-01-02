// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SwiftData
import SwiftUI
import Testing
@testable import Pesto

@Suite("PR 5 macOS Wave 3 NSCollectionView rail and MetaRowPlanner")
@MainActor
struct MacPR5CollectionRailTests {
    // MARK: - ShelfRailGeometry

    @Test("When scrolled in LTR and RTL, then leadingOffset matches distance from card 0")
    func whenScrolledLTRAndRTL_thenLeadingOffsetMatchesDistanceFromCardZero() {
        let docWidth: CGFloat = 5000
        let viewport: CGFloat = 1200

        // LTR: origin.x = 0 -> leadingOffset = 0; origin.x = 640 -> leadingOffset = 640
        #expect(ShelfRailGeometry.leadingOffset(
            documentWidth: docWidth, visibleRect: CGRect(x: 0, y: 0, width: viewport, height: 200), isRTL: false
        ) == 0)
        #expect(ShelfRailGeometry.leadingOffset(
            documentWidth: docWidth, visibleRect: CGRect(x: 640, y: 0, width: viewport, height: 200), isRTL: false
        ) == 640)

        // RTL: start is at maxX = docWidth (origin.x = 3800) -> leadingOffset = 0
        let rtlStart = ShelfRailGeometry.startOriginX(documentWidth: docWidth, viewportWidth: viewport, isRTL: true)
        #expect(rtlStart == 3800)
        #expect(ShelfRailGeometry.leadingOffset(
            documentWidth: docWidth, visibleRect: CGRect(x: rtlStart, y: 0, width: viewport, height: 200), isRTL: true
        ) == 0)
        // Scrolling 500 pt toward later cards in RTL decreases origin.x by 500
        #expect(ShelfRailGeometry.leadingOffset(
            documentWidth: docWidth,
            visibleRect: CGRect(x: rtlStart - 500, y: 0, width: viewport, height: 200),
            isRTL: true
        ) == 500)
    }

    @Test("When centering a card in LTR or RTL, then CardMenuAnchor hit-tests the centered card")
    func whenCenteringCard_thenCardMenuAnchorMatches() {
        let cardSize = CGSize(width: 200, height: 180)
        let count = 50
        let docWidth = CardMenuAnchor.leadingMargin * 2
            + CGFloat(count) * cardSize.width
            + CGFloat(count - 1) * CardMenuAnchor.cardSpacing
        let viewportWidth: CGFloat = 1000
        let bounds = NSRect(x: 0, y: 0, width: viewportWidth, height: cardSize.height + ShelfHeight.liftRoom)

        for isRTL in [false, true] {
            let originX = ShelfRailGeometry.centeredOriginX(
                forIndex: 20,
                cardWidth: cardSize.width,
                viewportWidth: viewportWidth,
                documentWidth: docWidth,
                isRTL: isRTL
            )
            let visible = CGRect(x: originX, y: 0, width: viewportWidth, height: bounds.height)
            let leadingOffset = ShelfRailGeometry.leadingOffset(
                documentWidth: docWidth, visibleRect: visible, isRTL: isRTL
            )
            let geometry = CardMenuAnchor.Geometry(
                bounds: bounds, scrollOffsetX: leadingOffset, cardSize: cardSize, isRTL: isRTL
            )
            let center = CardMenuAnchor.cardCenter(at: 20, in: geometry)
            #expect(center != nil)
            if let center {
                #expect(abs(center.x - viewportWidth / 2) <= 1.0)
                #expect(CardMenuAnchor.cardIndex(at: center, in: geometry, itemCount: count) == 20)
            }
        }
    }

    // MARK: - MetaRowPlanner (ADR 0015 5-step width cascade)

    private func makeCascadeInput(
        texts: [String],
        width: CGFloat,
        markGivesWay: Bool = true,
        markUsesShape: Bool = false
    )
    -> MetaRowPlanner.Input {
        MetaRowPlanner.Input(
            availableWidth: width,
            texts: texts,
            onPicture: false,
            isBold: false,
            hasShortcut: true,
            shortcutOverPictureOrColor: false,
            hasMark: true,
            markWidth: 12.5,
            markGivesWayWhenNarrow: markGivesWay,
            markUsesShape: markUsesShape,
            showsGIF: true,
            stateMarksWidth: 12,
            collectionNamedWidth: 74,
            collectionIconOnlyWidth: 24,
            sensitivityBadgeWidth: nil
        )
    }

    @Test("When width shrinks across breakpoints, then MetaRowPlanner follows ADR 0015's 5-step cascade")
    func whenWidthShrinks_thenMetaRowPlannerFollowsCascade() {
        let texts = ["Xcode · 4m ago · 149 characters", "Xcode · 4m ago", "4m ago"]
        let probe = makeCascadeInput(texts: texts, width: 500)
        func req(_ plan: MetaRowPlanner.Plan, text: String) -> CGFloat {
            MetaRowPlanner.requiredWidth(for: plan, textWidth: MetaRowPlanner.textWidth(text), input: probe)
        }
        let fullW = req(.init(text: texts[0], namesCollection: true, showsGIF: true, showsMark: true), text: texts[0])
        let midW = req(.init(text: texts[1], namesCollection: true, showsGIF: true, showsMark: true), text: texts[1])
        let iconW = req(.init(text: texts[2], namesCollection: false, showsGIF: true, showsMark: true), text: texts[2])
        let noGIFW = req(
            .init(text: texts[2], namesCollection: false, showsGIF: false, showsMark: true), text: texts[2]
        )
        let noMarkW = req(
            .init(text: texts[2], namesCollection: false, showsGIF: false, showsMark: false), text: texts[2]
        )

        #expect(MetaRowPlanner.plan(makeCascadeInput(texts: texts, width: fullW + 1))
            == .init(text: texts[0], namesCollection: true, showsGIF: true, showsMark: true))
        let medium = MetaRowPlanner.plan(makeCascadeInput(texts: texts, width: midW + 1))
        #expect(medium.text == texts[1] && medium.namesCollection)
        let compact = MetaRowPlanner.plan(makeCascadeInput(texts: texts, width: iconW + 1))
        #expect(compact.text == texts[2] && !compact.namesCollection && compact.showsGIF && compact.showsMark)
        let noGIF = MetaRowPlanner.plan(makeCascadeInput(texts: texts, width: noGIFW + 1))
        #expect(noGIF.text == texts[2] && !noGIF.showsGIF && noGIF.showsMark)
        let noMark = MetaRowPlanner.plan(makeCascadeInput(texts: texts, width: noMarkW + 1, markGivesWay: true))
        #expect(noMark.text == texts[2] && !noMark.showsGIF && !noMark.showsMark)
        let ultraPlain = MetaRowPlanner.plan(
            makeCascadeInput(texts: texts, width: noMarkW - 20, markGivesWay: true, markUsesShape: false)
        )
        #expect(ultraPlain.text == nil && !ultraPlain.showsMark)
        let ultraShape = MetaRowPlanner.plan(
            makeCascadeInput(texts: texts, width: noMarkW - 20, markGivesWay: false, markUsesShape: true)
        )
        #expect(ultraShape.text == nil && ultraShape.showsMark)
        #expect(MetaRowPlanner.textWidth("Xcode · 4m ago", isBold: true)
            >= MetaRowPlanner.textWidth("Xcode · 4m ago", isBold: false))
        MetaRowPlanner.clearCache()
        #expect(MetaRowPlanner.textWidth("Xcode · 4m ago", isBold: false) > 0)
    }

    @Test("When duplicate UUIDs arrive, then ShelfCollectionCoordinator deduplicates without crashing")
    func whenDuplicateUUIDsArrive_thenCoordinatorDeduplicatesSafely() throws {
        let harness = try makeRailHarness(itemCount: 3)
        defer { harness.coordinator.teardown() }

        let dupes = [harness.items[0], harness.items[1], harness.items[0], harness.items[2]]
        let state = makeSnapshotState(items: dupes, cardSize: harness.cardSize)
        harness.coordinator.apply(state: state, scrollView: harness.scrollView, collectionView: harness.collectionView)
        #expect(harness.collectionView.numberOfItems(inSection: 0) == 3)
    }

    @Test("When RTL paginates or mounts with zero bounds, then leadingOffset stays glued to the leading edge")
    func whenRTLPaginatesOrMountsWithZeroBounds_thenLeadingOffsetStaysStable() throws {
        let harness = try makeRailHarness(itemCount: 40)
        defer { harness.coordinator.teardown() }

        // Start in RTL: must land at leading edge (leadingOffset == 0, origin.x == maxScrollX)
        let initialRTL = makeSnapshotState(
            items: Array(harness.items.prefix(20)),
            cardSize: harness.cardSize,
            isRTL: true
        )
        harness.coordinator.apply(
            state: initialRTL,
            scrollView: harness.scrollView,
            collectionView: harness.collectionView
        )
        #expect(abs(harness.trigger.scrollOffsetX) <= 1.0)
        #expect(harness.scrollView.contentView.bounds.origin.x > 2000)

        // Scroll 600 pt toward older clips in RTL, then paginate +20 older items: leadingOffset must stay ~600, not
        // jump
        let doc20 = ShelfRailGeometry.contentWidth(
            itemCount: 20, cardWidth: harness.cardSize.width, viewportWidth: harness.scrollView.contentView.bounds.width
        )
        let originAt600 = ShelfRailGeometry.originX(
            forLeadingOffset: 600, documentWidth: doc20, viewportWidth: harness.scrollView.contentView.bounds.width,
            isRTL: true
        )
        harness.scrollView.contentView.setBoundsOrigin(NSPoint(x: originAt600, y: 0))
        harness.scrollView.reflectScrolledClipView(harness.scrollView.contentView)

        let paginatedRTL = makeSnapshotState(items: harness.items, cardSize: harness.cardSize, isRTL: true)
        harness.coordinator.apply(
            state: paginatedRTL,
            scrollView: harness.scrollView,
            collectionView: harness.collectionView
        )
        #expect(abs(harness.trigger.scrollOffsetX - 600) <= 1.5)
    }

    // MARK: - ShelfCollectionItem pooling & reuse hygiene

    @Test("When ShelfCollectionItem is recycled across clips, then it reuses one SafeHostingView and clears cleanly")
    func whenShelfCollectionItemRecycled_thenReusesSingleSafeHostingViewAndClears() throws {
        let container = try ModelContainerSetup.makeInMemory()
        let ctx = ModelContext(container)
        let clipA = ClipboardItem(
            type: .text, sourceAppName: "Notes", previewText: "Alpha clip",
            contentHash: UUID().uuidString, byteSize: 10, deviceID: "dev", sequenceNumber: 1
        )
        let clipB = ClipboardItem(
            type: .text, sourceAppName: "Safari", previewText: "Beta clip",
            contentHash: UUID().uuidString, byteSize: 9, deviceID: "dev", sequenceNumber: 2
        )
        ctx.insert(clipA)
        ctx.insert(clipB)

        let appState = AppState()
        let shared = makeSharedContext(appState: appState, modelContext: ctx)
        let cell = ShelfCollectionItem()
        cell.loadView()
        cell.view.frame = NSRect(x: 0, y: 0, width: 200, height: 180 + ShelfHeight.liftRoom)

        cell.configure(with: makeConfig(item: clipA, index: 0), shared: shared)
        let firstHost = cell.view.subviews.first as? SafeHostingView
        #expect(firstHost != nil)
        #expect(cell.view.subviews.count == 1)
        #expect(firstHost?.allowsFirstMouse == true)

        // Recycle for Clip B: must keep the exact same SafeHostingView instance
        cell.prepareForReuse()
        cell.configure(with: makeConfig(item: clipB, index: 1), shared: shared)
        let secondHost = cell.view.subviews.first as? SafeHostingView
        #expect(secondHost === firstHost)
        #expect(cell.view.subviews.count == 1)

        // Clear on didEndDisplaying / lock must keep the host alive while dropping the clip
        cell.clear()
        #expect(cell.view.subviews.first === firstHost)
    }

    @Test("When ShelfCollectionView renders 500 items, then NSCollectionView pools visible cells and clears on lock")
    func whenShelfCollectionViewRenders500Items_thenPoolsVisibleCellsAndClearsOnLock() throws {
        let harness = try makeRailHarness(itemCount: 500)
        defer { harness.coordinator.teardown() }

        let initial = makeSnapshotState(items: harness.items, cardSize: harness.cardSize)
        harness.coordinator.apply(
            state: initial,
            scrollView: harness.scrollView,
            collectionView: harness.collectionView
        )
        harness.scrollView.layoutSubtreeIfNeeded()
        harness.collectionView.layoutSubtreeIfNeeded()

        let visibleCount = harness.collectionView.visibleItems().count
        #expect(visibleCount > 0 && visibleCount <= 18, "Expected pooled visible cells (1...18), got \(visibleCount)")

        let jumped = makeSnapshotState(
            items: harness.items,
            cardSize: harness.cardSize,
            scrollRequest: ShelfScrollRequest(id: harness.items[250].id, animated: false)
        )
        harness.coordinator.apply(state: jumped, scrollView: harness.scrollView, collectionView: harness.collectionView)
        #expect(harness.trigger.scrollOffsetX > 10_000)

        let reset = makeSnapshotState(items: harness.items, cardSize: harness.cardSize, scrollToStartToken: 1)
        harness.coordinator.apply(state: reset, scrollView: harness.scrollView, collectionView: harness.collectionView)
        #expect(harness.trigger.scrollOffsetX == 0)

        let locked = makeSnapshotState(
            items: [], cardSize: harness.cardSize, isHidden: true, isLocked: true, scrollToStartToken: 1, revision: 2
        )
        harness.coordinator.apply(state: locked, scrollView: harness.scrollView, collectionView: harness.collectionView)
        #expect(harness.scrollView.isHidden == true)
        #expect(harness.collectionView.numberOfItems(inSection: 0) == 0)

        // Expert #8 regression: `willDisplay` must reconcile a previously-cleared offscreen cell against current state.
        let unlocked = makeSnapshotState(
            items: harness.items,
            cardSize: harness.cardSize,
            scrollToStartToken: 1,
            revision: 3
        )
        harness.coordinator.apply(
            state: unlocked,
            scrollView: harness.scrollView,
            collectionView: harness.collectionView
        )
        let offscreenCell = ShelfCollectionItem()
        offscreenCell.loadView()
        offscreenCell.clear()
        harness.coordinator.collectionView(
            harness.collectionView, willDisplay: offscreenCell, forRepresentedObjectAt: IndexPath(item: 5, section: 0)
        )
        #expect(offscreenCell.cellModel?.item?.id == harness.items[5].id)
    }

    // MARK: - Helpers

    private struct RailHarness {
        let items: [ClipboardItem]
        let cardSize: CGSize
        let trigger: ShelfScrollTrigger
        let scrollView: ShelfRailScrollView
        let collectionView: ShelfRailCollectionView
        let coordinator: ShelfCollectionCoordinator
        let window: NSWindow
        let shared: ShelfCardSharedContext
    }

    private func makeRailHarness(itemCount: Int, isPicture: (Int) -> Bool = { _ in false }) throws -> RailHarness {
        let container = try ModelContainerSetup.makeInMemory()
        let ctx = ModelContext(container)
        let items = (0..<itemCount).map { idx -> ClipboardItem in
            let item = ClipboardItem(
                type: isPicture(idx) ? .image : .text, sourceAppName: "Notes", previewText: "Clip \(idx)",
                contentHash: "hash-\(idx)", byteSize: 8, deviceID: "dev", sequenceNumber: Int64(idx)
            )
            ctx.insert(item)
            return item
        }
        let appState = AppState()
        let shared = makeSharedContext(appState: appState, modelContext: ctx)
        let trigger = ShelfScrollTrigger()
        let cardSize = CardSize.dimensions(sizeRaw: Setting.cardSize.defaultValue, customWidth: 0)
        let coordinator = ShelfCollectionCoordinator(shared: shared, scrollTrigger: trigger, modelContainer: container)
        let layout = NSCollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        layout.minimumInteritemSpacing = 0
        layout.minimumLineSpacing = CardMenuAnchor.cardSpacing
        layout.sectionInset = NSEdgeInsets(
            top: 0, left: CardMenuAnchor.leadingMargin, bottom: 0, right: CardMenuAnchor.leadingMargin
        )
        layout.itemSize = CGSize(width: cardSize.width, height: cardSize.height + ShelfHeight.liftRoom)
        let collectionView = ShelfRailCollectionView()
        collectionView.collectionViewLayout = layout
        collectionView.register(ShelfCollectionItem.self, forItemWithIdentifier: ShelfCollectionItem.reuseIdentifier)
        let frame = NSRect(x: 0, y: 0, width: 1200, height: cardSize.height + ShelfHeight.liftRoom)
        let scrollView = ShelfRailScrollView(frame: frame)
        scrollView.contentView.postsBoundsChangedNotifications = true
        scrollView.documentView = collectionView
        let window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = scrollView
        coordinator.attach(scrollView: scrollView, collectionView: collectionView, layout: layout)
        return RailHarness(
            items: items, cardSize: cardSize, trigger: trigger, scrollView: scrollView,
            collectionView: collectionView, coordinator: coordinator, window: window,
            shared: shared
        )
    }

    private func makeSnapshotState(
        items: [ClipboardItem],
        cardSize: CGSize,
        isHidden: Bool = false,
        isLocked: Bool = false,
        isRTL: Bool = false,
        scrollToStartToken: Int = 0,
        scrollRequest: ShelfScrollRequest? = nil,
        revision: Int = 1,
        animates: Bool = false,
        selection: GridSelection = GridSelection()
    )
    -> ShelfCollectionView.SnapshotState {
        ShelfCollectionView.SnapshotState(
            items: items,
            totalCount: items.count,
            isHidden: isHidden,
            isHostVisible: !isHidden,
            isHistoryLocked: isLocked,
            isPrivacyBlurred: false,
            cardSize: cardSize,
            isRTL: isRTL,
            selection: selection,
            flashedID: nil,
            suggestedID: nil,
            revealedCoverIDs: [],
            revealedSecretIDs: [],
            shouldAnimateDiff: animates,
            scrollToStartToken: scrollToStartToken,
            scrollRequest: scrollRequest,
            visualRevision: revision
        )
    }

    private func makeRowContext(acceptsReorderDrop: Bool) -> GridView.CardRowContext {
        GridView.CardRowContext(
            collections: [],
            showsFirstCopyTime: acceptsReorderDrop,
            isBlurred: false,
            detailSuppressed: false,
            cardSettings: .current(),
            acceptsReorderDrop: acceptsReorderDrop
        )
    }

    private func makeSharedContext(appState: AppState, modelContext: ModelContext) -> ShelfCardSharedContext {
        ShelfCardSharedContext(
            appState: appState,
            shelfActions: appState.asShelfActions,
            modelContext: modelContext,
            focusState: ShelfFocusState(),
            focusAnchor: CardMenuAnchor(),
            scrollState: ShelfScrollState(),
            cardInsertion: CardInsertionModel(),
            dragCoordinator: CardDragCoordinator(),
            cardActions: CardActions(),
            clipEditor: ClipEditor(
                context: modelContext,
                historyStore: nil,
                report: { _, _ in },
                didEdit: {},
                undoHistory: appState.undoHistory,
                learnedRules: nil,
                isLocked: { false }
            ),
            rowContext: makeRowContext(acceptsReorderDrop: false),
            onReorderItem: { _, _, _ in },
            onReorderAccessibilityMove: { _, _ in }
        )
    }

    private func makeConfig(item: ClipboardItem, index: Int) -> ShelfCardCellModel.Configuration {
        ShelfCardCellModel.Configuration(
            item: item,
            index: index,
            pickNumber: nil,
            hasSelection: false,
            isFlashing: false,
            isSuggested: false,
            revealedFromOutside: false,
            secretRevealedFromOutside: false
        )
    }
}

extension MacPR5CollectionRailTests {
    @Test("When the rail switches lists and reorder drops turn on, then a card that stays keeps its picture")
    func whenTheRailSwitchesLists_thenCardsThatStayKeepTheirPictures() async throws {
        let red = NSImage(size: NSSize(width: 64, height: 64), flipped: false) { rect in
            NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1).setFill()
            rect.fill()
            return true
        }
        let harness = try makeRailHarness(itemCount: 12, isPicture: { $0.isMultiple(of: 2) })
        defer { harness.coordinator.teardown() }
        harness.window.isReleasedWhenClosed = false
        harness.window.orderFront(nil)
        defer { harness.window.orderOut(nil) }
        let pictures = harness.items.filter { $0.type == .image }

        func blankCards() throws -> Int {
            let cells = harness.collectionView.visibleItems().filter {
                ($0 as? ShelfCollectionItem)?.cellModel?.item?.type == .image
            }
            #expect(!cells.isEmpty)
            return try cells.count(where: { cell in
                cell.view.layoutSubtreeIfNeeded()
                let rep = try #require(cell.view.bitmapImageRepForCachingDisplay(in: cell.view.bounds))
                cell.view.cacheDisplay(in: cell.view.bounds, to: rep)
                let color = try #require(
                    rep.colorAt(x: rep.pixelsWide / 2, y: rep.pixelsHigh / 2)?.usingColorSpace(.sRGB)
                )
                return !(color.redComponent > 0.7 && color.greenComponent < 0.3)
            })
        }
        func show(_ items: [ClipboardItem], inCollection: Bool, revision: Int) async throws {
            harness.shared.rowContext = makeRowContext(acceptsReorderDrop: inCollection)
            harness.shared.inCollection = inCollection
            let state = makeSnapshotState(
                items: items, cardSize: harness.cardSize, revision: revision, animates: true
            )
            harness.coordinator.apply(
                state: state, scrollView: harness.scrollView, collectionView: harness.collectionView
            )
            try await Task.sleep(for: .milliseconds(500))
        }

        for (step, inCollection) in [false, true, false, true].enumerated() {
            for item in pictures {
                ThumbnailCache.shared.store(.init(image: red, isAnimated: false, byteSize: item.byteSize), for: item.id)
            }
            try await show(inCollection ? pictures : harness.items, inCollection: inCollection, revision: step * 2 + 1)
            #expect(try blankCards() == 0)
            // The shared cache hides a card that lost its own picture, so it goes before the cards draw again.
            for item in pictures {
                ThumbnailCache.shared.remove(for: item.id)
            }
            for cell in harness.collectionView.visibleItems() {
                (cell as? ShelfCollectionItem)?.cellModel?.pickNumber = 1
            }
            try await Task.sleep(for: .milliseconds(200))
            #expect(try blankCards() == 0, "step \(step)")
        }
    }

    @Test("When a picked clip is taken out, then the other cards on the rail show their new numbers")
    func whenAPickIsTakenOut_thenTheOtherCardsAreRenumbered() throws {
        let harness = try makeRailHarness(itemCount: 40)
        defer { harness.coordinator.teardown() }
        let ids = harness.items.map(\.id)
        func numbers(picking picked: [UUID]) throws -> [Int?] {
            harness.coordinator.apply(
                state: makeSnapshotState(
                    items: harness.items, cardSize: harness.cardSize, selection: GridSelection(picked)
                ),
                scrollView: harness.scrollView, collectionView: harness.collectionView
            )
            harness.collectionView.layoutSubtreeIfNeeded()
            return try (0..<3).map { index in
                let cell = harness.collectionView.item(at: IndexPath(item: index, section: 0))
                return try #require((cell as? ShelfCollectionItem)?.cellModel).pickNumber
            }
        }

        #expect(try numbers(picking: [ids[0], ids[2], ids[1]]) == [1, 3, 2])
        #expect(try numbers(picking: [ids[2], ids[1]]) == [nil, 2, 1])
    }

    @Test("When a clip on screen is pinned or edited, then an SVG card loads the picture it let go of")
    func whenAnSVGClipChanges_thenItsPictureComesBack() async throws {
        let container = try ModelContainerSetup.makeInMemory()
        let ctx = ModelContext(container)
        let item = ClipboardItem(
            type: .code, sourceAppName: "Figma", previewText: "<svg/>", contentHash: UUID().uuidString,
            byteSize: 6, deviceID: "dev", sequenceNumber: 1
        )
        item.detectedLanguage = ClipboardItem.svgLanguage
        ctx.insert(item)
        let red = NSImage(size: NSSize(width: 64, height: 64), flipped: false) { rect in
            NSColor(srgbRed: 1, green: 0, blue: 0, alpha: 1).setFill()
            rect.fill()
            return true
        }
        ThumbnailCache.shared.store(.init(image: red, isAnimated: false, byteSize: item.byteSize), for: item.id)
        defer { ThumbnailCache.shared.remove(for: item.id) }
        let cell = ShelfCollectionItem()
        cell.loadView()
        cell.view.frame = NSRect(x: 0, y: 0, width: 200, height: 180 + ShelfHeight.liftRoom)
        let window = NSWindow(
            contentRect: cell.view.frame, styleMask: [.borderless], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = cell.view
        window.orderFront(nil)
        defer { window.orderOut(nil) }
        cell.configure(
            with: makeConfig(item: item, index: 0),
            shared: makeSharedContext(appState: AppState(), modelContext: ctx)
        )
        try await Task.sleep(for: .milliseconds(300))

        cell.cellModel?.drawnStateHash = 7
        try await Task.sleep(for: .milliseconds(300))
        // The shared cache hides a card that lost its own picture, so it goes before the card draws again.
        ThumbnailCache.shared.remove(for: item.id)
        cell.cellModel?.pickNumber = 1
        try await Task.sleep(for: .milliseconds(200))

        cell.view.layoutSubtreeIfNeeded()
        let rep = try #require(cell.view.bitmapImageRepForCachingDisplay(in: cell.view.bounds))
        cell.view.cacheDisplay(in: cell.view.bounds, to: rep)
        let color = try #require(rep.colorAt(x: rep.pixelsWide / 2, y: rep.pixelsHigh / 2)?.usingColorSpace(.sRGB))
        #expect(color.redComponent > 0.7 && color.greenComponent < 0.3)
    }
}
