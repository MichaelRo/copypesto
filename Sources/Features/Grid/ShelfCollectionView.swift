// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SwiftData
import SwiftUI

/// Pure coordinate math for the horizontal `NSCollectionView` card rail, shared by live scroll reporting,
/// programmatic focus centering, and unit tests for both LTR and RTL layouts.
enum ShelfRailGeometry {
    /// Deterministic horizontal document width matching `NSCollectionViewFlowLayout` (never relies on stale
    /// `collectionView.bounds.width` after an animated shrink).
    static func contentWidth(
        itemCount: Int,
        cardWidth: CGFloat,
        spacing: CGFloat = CardMenuAnchor.cardSpacing,
        leadingMargin: CGFloat = CardMenuAnchor.leadingMargin,
        viewportWidth: CGFloat
    )
    -> CGFloat {
        guard itemCount > 0 else { return max(0, viewportWidth) }
        let itemsWidth = CGFloat(itemCount) * cardWidth + CGFloat(max(0, itemCount - 1)) * spacing
        return max(viewportWidth, leadingMargin * 2 + itemsWidth)
    }

    /// Distance scrolled away from the leading edge (`0` at card 0, positive toward later cards), matching
    /// `CardMenuAnchor.Geometry.scrollOffsetX` in both LTR and RTL.
    static func leadingOffset(documentWidth: CGFloat, visibleRect: CGRect, isRTL: Bool) -> CGFloat {
        if isRTL {
            max(0, documentWidth - visibleRect.maxX)
        } else {
            max(0, visibleRect.minX)
        }
    }

    /// Leading-edge `clipView.bounds.origin.x` for card 0 (`0` in LTR, `maxScrollX` in RTL).
    static func startOriginX(documentWidth: CGFloat, viewportWidth: CGFloat, isRTL: Bool) -> CGFloat {
        let maxScrollX = max(0, documentWidth - viewportWidth)
        return isRTL ? maxScrollX : 0
    }

    /// `clipView.bounds.origin.x` corresponding to a given `leadingOffset`, clamped to `[0, maxScrollX]`.
    static func originX(
        forLeadingOffset leadingOffset: CGFloat,
        documentWidth: CGFloat,
        viewportWidth: CGFloat,
        isRTL: Bool
    )
    -> CGFloat {
        let maxScrollX = max(0, documentWidth - viewportWidth)
        let clamped = min(max(0, leadingOffset), maxScrollX)
        return isRTL ? (maxScrollX - clamped) : clamped
    }

    /// Clamped `clipView.bounds.origin.x` that centers card `index` horizontally in `viewportWidth`.
    static func centeredOriginX(
        forIndex index: Int,
        cardWidth: CGFloat,
        spacing: CGFloat = CardMenuAnchor.cardSpacing,
        leadingMargin: CGFloat = CardMenuAnchor.leadingMargin,
        viewportWidth: CGFloat,
        documentWidth: CGFloat,
        isRTL: Bool
    )
    -> CGFloat {
        let stride = cardWidth + spacing
        let cardCenterFromLeading = leadingMargin + CGFloat(index) * stride + cardWidth / 2
        let desiredLeadingOffset = cardCenterFromLeading - viewportWidth / 2
        return originX(
            forLeadingOffset: desiredLeadingOffset,
            documentWidth: documentWidth,
            viewportWidth: viewportWidth,
            isRTL: isRTL
        )
    }
}

/// Custom `NSScrollView` for the horizontal card rail: accepts first mouse inside non-activating panels, translates
/// discrete mouse scroll-wheel vertical deltas into horizontal scrolling, and tracks pointer movement so hover dwell
/// arms reliably over the native AppKit scroll view.
@MainActor
final class ShelfRailScrollView: NSScrollView {
    var onPointerMoved: ((NSPoint) -> Void)?
    var onDiscreteScroll: (() -> Void)?
    var onLayoutSizeChanged: (() -> Void)?
    var contentWidthProvider: (() -> CGFloat)?
    var isRTL = false
    private var pointerTrackingArea: NSTrackingArea?
    private var lastViewportWidth: CGFloat = 0
    private var resizeTask: Task<Void, Never>?

    override func acceptsFirstMouse(for _: NSEvent?) -> Bool {
        true
    }

    override func layout() {
        super.layout()
        let width = contentView.bounds.width
        if abs(width - lastViewportWidth) > 0.5 {
            lastViewportWidth = width
            resizeTask?.cancel()
            resizeTask = Task { @MainActor [weak self] in
                guard let self, !Task.isCancelled else { return }
                self.onLayoutSizeChanged?()
            }
        }
    }

    func cancelPendingLayoutNotifications() {
        resizeTask?.cancel()
        resizeTask = nil
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let pointerTrackingArea { removeTrackingArea(pointerTrackingArea) }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.activeAlways, .mouseMoved, .inVisibleRect],
            owner: self
        )
        addTrackingArea(area)
        pointerTrackingArea = area
    }

    override func mouseMoved(with event: NSEvent) {
        super.mouseMoved(with: event)
        onPointerMoved?(NSEvent.mouseLocation)
    }

    override func scrollWheel(with event: NSEvent) {
        // Discrete vertical scroll-wheel mice send only `scrollingDeltaY` without touch phases; translate into
        // horizontal rail movement just like SwiftUI `ScrollView(.horizontal)`.
        if !event.hasPreciseScrollingDeltas, abs(event.scrollingDeltaX) < 0.01, abs(event.scrollingDeltaY) > 0.01 {
            let delta = event.scrollingDeltaY * 14
            let docWidth = contentWidthProvider?() ?? documentView?.bounds.width ?? 0
            let maxX = max(0, docWidth - contentView.bounds.width)
            let direction: CGFloat = isRTL ? 1 : -1
            let nextX = min(max(0, contentView.bounds.origin.x + delta * direction), maxX)
            if abs(nextX - contentView.bounds.origin.x) > 0.1 {
                onDiscreteScroll?()
                contentView.setBoundsOrigin(NSPoint(x: nextX, y: contentView.bounds.origin.y))
                reflectScrolledClipView(contentView)
            }
            return
        }
        super.scrollWheel(with: event)
    }
}

/// Non-selectable horizontal `NSCollectionView` that exposes the background context menu (`New Clip…`, `New Snippet…`)
/// when right-clicking empty rail space outside any card.
@MainActor
final class ShelfRailCollectionView: NSCollectionView {
    static let fullPrepareLimit = 30

    var buildBackgroundMenu: (() -> NSMenu?)?

    override func acceptsFirstMouse(for _: NSEvent?) -> Bool {
        true
    }

    override func menu(for _: NSEvent) -> NSMenu? {
        buildBackgroundMenu?()
    }
}

/// AppKit `NSCollectionView` horizontal card rail replacing SwiftUI `LazyHStack` (P2-2).
/// Pools ~14–18 `ShelfCollectionItem` (`SafeHostingView`) cells across 5,000+ clips, drives diffable snapshots on
/// structural changes, updates visible cells in place on state changes, and pre-warms upcoming image thumbnails via
/// `NSCollectionViewPrefetching`.
struct ShelfCollectionView: NSViewRepresentable {
    struct SnapshotState {
        let items: [ClipboardItem]
        let totalCount: Int
        let isHidden: Bool
        let isHostVisible: Bool
        let isHistoryLocked: Bool
        let isPrivacyBlurred: Bool
        let cardSize: CGSize
        let isRTL: Bool
        let selection: GridSelection
        let flashedID: UUID?
        let suggestedID: UUID?
        let revealedCoverIDs: Set<UUID>
        let revealedSecretIDs: Set<UUID>
        let shouldAnimateDiff: Bool
        let scrollToStartToken: Int
        let scrollRequest: ShelfScrollRequest?
        /// Monotonic revision bumped whenever non-structural inputs (`rowContext`, `isLight`, `hideSecretsGeneration`,
        /// `showRequest`, `unavailableHotkeySlots`, `mediaRevision`, `filterEditGeneration`, etc.) change.
        let visualRevision: Int
        /// Monotonic counter bumped whenever `items` is replaced (eliminates raw buffer-pointer ABA hazards).
        var listingVersion: UInt64 = 0
        /// True during Pass 1 of `GridView.body` while an `.onChange` catch-up relist is pending.
        var isFilterPending = false
    }

    let state: SnapshotState
    let syncValues: ShelfCardSharedContext.SyncValues
    let shared: ShelfCardSharedContext
    let scrollTrigger: ShelfScrollTrigger
    let modelContainer: ModelContainer
    let onLiveScrollChanged: (Bool) -> Void
    let onDiscreteScroll: () -> Void
    let onPointerMoved: (NSPoint) -> Void
    let onNeedsMoreItems: () -> Void
    let buildBackgroundMenu: () -> NSMenu?

    func makeCoordinator() -> ShelfCollectionCoordinator {
        ShelfCollectionCoordinator(
            shared: shared,
            scrollTrigger: scrollTrigger,
            modelContainer: modelContainer
        )
    }

    func makeNSView(context: Context) -> ShelfRailScrollView {
        let layout = NSCollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        layout.minimumInteritemSpacing = 0
        layout.minimumLineSpacing = CardMenuAnchor.cardSpacing
        layout.sectionInset = NSEdgeInsets(
            top: 0,
            left: CardMenuAnchor.leadingMargin,
            bottom: 0,
            right: CardMenuAnchor.leadingMargin
        )
        layout.itemSize = CGSize(
            width: state.cardSize.width,
            height: state.cardSize.height + ShelfHeight.liftRoom
        )

        let collectionView = ShelfRailCollectionView()
        collectionView.collectionViewLayout = layout
        collectionView.isSelectable = false
        collectionView.allowsMultipleSelection = false
        collectionView.backgroundColors = [.clear]
        collectionView.focusRingType = .none
        collectionView.clipsToBounds = false
        collectionView.setAccessibilityLabel(String(localized: "Clipboard cards"))
        collectionView.register(
            ShelfCollectionItem.self,
            forItemWithIdentifier: ShelfCollectionItem.reuseIdentifier
        )

        let scrollView = ShelfRailScrollView()
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.hasHorizontalScroller = false
        scrollView.hasVerticalScroller = false
        scrollView.scrollerStyle = .overlay
        scrollView.horizontalScrollElasticity = .allowed
        scrollView.verticalScrollElasticity = .none
        scrollView.focusRingType = .none
        scrollView.contentView.postsBoundsChangedNotifications = true
        scrollView.documentView = collectionView
        scrollView.setAccessibilityLabel(String(localized: "Clips"))

        context.coordinator.attach(scrollView: scrollView, collectionView: collectionView, layout: layout)
        updateCoordinator(context.coordinator, scrollView: scrollView, collectionView: collectionView)
        return scrollView
    }

    func updateNSView(_ scrollView: ShelfRailScrollView, context: Context) {
        guard let collectionView = scrollView.documentView as? ShelfRailCollectionView else { return }
        updateCoordinator(context.coordinator, scrollView: scrollView, collectionView: collectionView)
    }

    static func dismantleNSView(_ scrollView: ShelfRailScrollView, coordinator: ShelfCollectionCoordinator) {
        scrollView.cancelPendingLayoutNotifications()
        scrollView.onPointerMoved = nil
        scrollView.onDiscreteScroll = nil
        scrollView.onLayoutSizeChanged = nil
        scrollView.contentWidthProvider = nil
        if let collectionView = scrollView.documentView as? ShelfRailCollectionView {
            collectionView.buildBackgroundMenu = nil
            collectionView.delegate = nil
            collectionView.prefetchDataSource = nil
        }
        coordinator.teardown()
    }

    private func updateCoordinator(
        _ coordinator: ShelfCollectionCoordinator,
        scrollView: ShelfRailScrollView,
        collectionView: ShelfRailCollectionView
    ) {
        shared.sync(syncValues)
        scrollView.onPointerMoved = onPointerMoved
        scrollView.onDiscreteScroll = onDiscreteScroll
        scrollView.isRTL = state.isRTL
        collectionView.buildBackgroundMenu = buildBackgroundMenu
        coordinator.onLiveScrollChanged = onLiveScrollChanged
        coordinator.onNeedsMoreItems = onNeedsMoreItems
        coordinator.apply(state: state, scrollView: scrollView, collectionView: collectionView)
    }
}
