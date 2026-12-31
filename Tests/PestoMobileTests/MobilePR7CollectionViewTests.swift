// SPDX-License-Identifier: MIT
import SwiftData
import SwiftUI
import Testing
import UIKit
@testable import PestoCore
@testable import PestoMobile

@Suite("PR 7 iOS Wave 3 UICollectionView grid (P2-1)", .serialized)
@MainActor
struct MobilePR7CollectionViewTests {
    private func collectionViews(in view: UIView) -> [LibraryClipCollectionView] {
        ((view as? LibraryClipCollectionView).map { [$0] } ?? []) + view.subviews.flatMap(collectionViews(in:))
    }

    private func settle(_ window: UIWindow) async throws {
        for _ in 0..<25 {
            window.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    @Test("LibraryCollectionLayout matches CardGridLayout columns, widths, and accessibility-capped heights")
    func whenContainerWidthAndTypeSizeVary_thenLayoutMetricsMatchCardGridLayout() {
        let phone = LibraryCollectionLayout.metrics(forContainerWidth: 393, typeSize: .large)
        #expect(phone.columns == 2)
        #expect(abs(phone.cardWidth - CardGridLayout.cardWidth(rowWidth: 393 - 32, columns: 2)) < 0.001)
        #expect(phone.compactHeight == nil)
        #expect(abs(phone.cardHeight - CardGridLayout.cardHeight(forWidth: phone.cardWidth)) < 0.001)

        let pad = LibraryCollectionLayout.metrics(forContainerWidth: 1024, typeSize: .large)
        #expect(pad.columns == 4)
        #expect(pad.compactHeight == nil)

        let padAX = LibraryCollectionLayout.metrics(forContainerWidth: 682, typeSize: .accessibility5)
        #expect(padAX.columns == 1)
        #expect(padAX.compactHeight != nil)
        #expect(padAX.cardHeight < CardGridLayout.cardHeight(forWidth: padAX.cardWidth))
    }

    @Test("LibraryCellState applies render keys and clears all clip references on reuse or lock")
    func whenCellStateCleared_thenReleasesClipAndResetsKey() {
        let state = LibraryCellState()
        let item = ClipboardItem(
            timestamp: .now, type: .text, previewText: "hello", contentHash: "pr7-cell", byteSize: 5,
            deviceID: "d", sequenceNumber: 1
        )
        let key = LibraryCellRenderKey(
            id: item.id,
            width: 180,
            height: nil,
            isFocused: true,
            collectionBadge: CardCollectionBadge(symbol: "star", name: "Work"),
            nsfwMode: .blur,
            appearance: .current(),
            reorder: nil,
            revision: ClipCard.Revision(item),
            showsReorderOverlay: true
        )

        state.apply(item: item, key: key)
        #expect(state.item === item)
        #expect(state.isFocused)
        #expect(state.showsReorderOverlay)
        #expect(state.lastRenderKey == key)

        state.clear()
        #expect(state.item == nil)
        #expect(state.collectionBadge == nil)
        #expect(state.revision == nil)
        #expect(!state.isFocused)
        #expect(!state.showsReorderOverlay)
        #expect(state.lastRenderKey == nil)
    }

    @Test(
        "Hosted LibraryGrid uses recycled LibraryClipCollectionView cells, scrolls vertically only, and wipes on empty"
    )
    func whenHostedWith80Clips_thenCollectionViewRecyclesCellsAndStaysVerticallyAligned() async throws {
        let scene = try await HostedScene.scene()
        let clips = try await MobileTestLibrary()
        for number in 0..<80 {
            try await clips.service.ingest(#require(ClipCapture.text("Clip number \(number)")))
        }
        try await clips.refreshed()
        let library = LibraryModel()
        let grid = LibraryGrid(store: clips.store, showsChipRow: false)
            .environment(clips.state)
            .environment(library)
            .modelContainer(clips.service.modelContainer)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 960, height: 700)
        window.rootViewController = UIHostingController(rootView: grid)
        window.isHidden = false
        defer { window.isHidden = true }

        try await settle(window)

        let cv = try #require(collectionViews(in: window).first)
        #expect(cv.accessibilityIdentifier == MobileAccessibilityID.clipGrid)
        #expect(cv.numberOfItems(inSection: 0) == 80)
        #expect(!cv.visibleCells.isEmpty)
        #expect(cv.visibleCells.count < 36, "Expected recycled cell pool, got \(cv.visibleCells.count)")
        #expect(cv.contentSize.height > cv.bounds.height)

        let targetY = min(1200, max(0, cv.contentSize.height - cv.bounds.height))
        cv.setContentOffset(CGPoint(x: -cv.adjustedContentInset.left, y: targetY), animated: false)
        try await settle(window)

        #expect(abs(cv.contentOffset.x + cv.adjustedContentInset.left) < 1)
        #expect(cv.visibleCells.count < 36)

        // Filtering to an empty query clears all tracked cells so no clip references linger in recycled cells.
        library.isSearching = true
        library.query = "no-such-clip-token-xyz"
        try await settle(window)

        #expect(cv.numberOfItems(inSection: 0) == 0)
        let lingering = cv.visibleCells.compactMap { $0 as? LibraryGridCell }.filter { $0.cellState.item != nil }
        #expect(lingering.isEmpty)
    }

    private func makeTestConfig(
        clips: MobileTestLibrary,
        ids: [UUID],
        library: LibraryModel,
        direction: LayoutDirection
    )
    -> LibraryCollectionView.Configuration {
        let indexByID = Dictionary(uniqueKeysWithValues: ids.enumerated().map { ($0.element, $0.offset) })
        return LibraryCollectionView.Configuration(
            ids: ids,
            indexByID: indexByID,
            animatesChange: false,
            suppressNextMoveAnimation: true,
            displayedScope: .all,
            reorderableCollectionID: nil,
            badgesByID: [:],
            nsfwMode: .blur,
            appearance: .current(),
            minute: .now,
            collections: [],
            focusedClip: ids.first,
            scrollToTopToken: 0,
            scrollToTopRequest: 0,
            typeSize: .large,
            layoutDirection: direction,
            scenePhase: .active,
            environment: .init(
                accent: .accentColor,
                accentLabel: .white,
                surface: .clear,
                cardFill: nil,
                differentiateWithoutColorOverride: nil,
                reduceTransparencyOverride: nil,
                typeSize: .large,
                horizontalSizeClass: .regular
            ),
            store: clips.store,
            appState: clips.state,
            library: library,
            reorderDrop: ReorderDropState(),
            onRefresh: {},
            onFocusChange: { _ in },
            onCopyFocused: { _ in },
            onOpenFocused: { _ in }
        )
    }

    @Test(
        "LibraryCollectionCoordinator maps LTR/RTL arrows and toggles cell isDisplayed via willDisplay/didEndDisplaying"
    )
    func whenCoordinatorHandlesLTRRTLAndDisplayLifecycle_thenBehavesExpectedly() async throws {
        let clips = try await MobileTestLibrary()
        for number in 0..<6 {
            try await clips.service.ingest(#require(ClipCapture.text("Item \(number)")))
        }
        try await clips.refreshed()
        let ids = clips.store.items.map(\.id)
        let library = LibraryModel()

        let ltr = LibraryCollectionCoordinator(config: makeTestConfig(
            clips: clips, ids: ids, library: library, direction: .leftToRight
        ))
        #expect(ltr.arrowDirection(for: .keyboardRightArrow) == .forward)
        #expect(ltr.arrowDirection(for: .keyboardLeftArrow) == .back)
        #expect(ltr.arrowDirection(for: .keyboardDownArrow) == .down)

        let rtl = LibraryCollectionCoordinator(config: makeTestConfig(
            clips: clips, ids: ids, library: library, direction: .rightToLeft
        ))
        #expect(rtl.arrowDirection(for: .keyboardLeftArrow) == .forward)
        #expect(rtl.arrowDirection(for: .keyboardRightArrow) == .back)

        // Verify didEndDisplaying stops active display (pausing GIFs) while keeping prepared cells warm
        // (and preserving mid-drag overlays), and prepareForReuse() drops the clip cleanly.
        let cv = ltr.makeCollectionView()
        ltr.update(collectionView: cv, config: ltr.config)
        let cell = LibraryGridCell(frame: .zero)
        #expect(cell.focusEffect == nil)
        #expect(!cell.cellState.isDisplayed)
        ltr.collectionView(cv, willDisplay: cell, forItemAt: IndexPath(item: 0, section: 0))
        #expect(cell.cellState.item?.id == ids[0])
        #expect(cell.cellState.isDisplayed)
        ltr.collectionView(cv, didEndDisplaying: cell, forItemAt: IndexPath(item: 0, section: 0))
        #expect(cell.cellState.item?.id == ids[0])
        #expect(!cell.cellState.isDisplayed)
        cell.prepareForReuse()
        #expect(cell.cellState.item == nil)
        #expect(!cell.cellState.isDisplayed)
        ltr.teardown(collectionView: cv)

        // Verify CardMediaState.releaseMedia() drops decrypted revealedText as well as bitmaps.
        let media = CardMediaState(revealedText: "sensitive-secret")
        #expect(media.revealedText == "sensitive-secret")
        media.releaseMedia()
        #expect(media.revealedText == nil)
    }
}
