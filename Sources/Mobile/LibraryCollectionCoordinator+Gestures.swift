// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI
import UIKit

/// Weak proxy breaking the `CADisplayLink` -> `LibraryCollectionCoordinator` retain cycle during edge auto-scroll.
@MainActor
private final class AutoScrollDisplayLinkProxy: NSObject {
    weak var coordinator: LibraryCollectionCoordinator?

    init(_ coordinator: LibraryCollectionCoordinator) {
        self.coordinator = coordinator
    }

    @objc
    func tick(_ link: CADisplayLink) {
        guard let coordinator else {
            link.invalidate()
            return
        }
        coordinator.handleAutoScrollTick(link)
    }
}

extension LibraryCollectionCoordinator: UICollectionViewDelegate, UICollectionViewDropDelegate,
    UIGestureRecognizerDelegate
{
    // MARK: - Cell Display Lifecycle (Stops Off-Screen GIF Playback & Drops Off-Screen State)

    func collectionView(
        _ collectionView: UICollectionView,
        willDisplay cell: UICollectionViewCell,
        forItemAt indexPath: IndexPath
    ) {
        guard let gridCell = cell as? LibraryGridCell else { return }
        if gridCell.cellState.item == nil, let id = dataSourceItemIdentifier(for: indexPath) {
            configureCell(gridCell, for: id)
        }
        gridCell.cellState.isDisplayed = gridCell.cellState.item != nil
        if let pending = pendingFocusIndexPath, pending == indexPath {
            preferredFocusedIndexPath = pending
            collectionView.setNeedsFocusUpdate()
            collectionView.updateFocusIfNeeded()
        }
    }

    func collectionView(_: UICollectionView, didEndDisplaying cell: UICollectionViewCell, forItemAt _: IndexPath) {
        // Mark off-screen to stop GIF animations while keeping prepared cells warm and preserving active drag/focus
        // state; `prepareForReuse()`, `clearAllTrackedCells()`, and `clearOffscreenTrackedCells()` wipe clip state on
        // recycle, History Lock, cover, scope, and teardown.
        (cell as? LibraryGridCell)?.cellState.isDisplayed = false
    }

    // MARK: - Hardware Keyboard Focus & Navigation

    func indexPathForPreferredFocusedView(in _: UICollectionView) -> IndexPath? {
        preferredFocusedIndexPath
    }

    func collectionView(
        _: UICollectionView,
        didUpdateFocusIn context: UICollectionViewFocusUpdateContext,
        with _: UIFocusAnimationCoordinator
    ) {
        guard let nextIndexPath = context.nextFocusedIndexPath else {
            // While stepping onto an offscreen row, UIKit can transiently report nil before the target cell displays.
            if pendingFocusIndexPath != nil { return }
            if context.previouslyFocusedIndexPath != nil, (activeFocusedID ?? config.focusedClip) != nil {
                preferredFocusedIndexPath = nil
                activeFocusedID = nil
                config.onFocusChange(nil)
            }
            return
        }
        preferredFocusedIndexPath = nextIndexPath
        if pendingFocusIndexPath == nextIndexPath {
            pendingFocusIndexPath = nil
        }
        guard let id = dataSourceItemIdentifier(for: nextIndexPath) else { return }
        activeFocusedID = id
        if config.focusedClip != id {
            config.onFocusChange(id)
        }
    }

    func handleKeyPress(_ key: UIKey) -> Bool {
        guard !config.appState.isHistoryLockedNow(),
              config.appState.keyRecoveryState == nil,
              !config.appState.secretReveal.isContentCovered,
              !isCurrentScopeLocked(),
              !LibraryQuickCopy.hasModalPresentation(library: config.library, appState: config.appState),
              !(config.environment.horizontalSizeClass == .compact && config.library.openClipID != nil),
              !appliedIDs.isEmpty else { return false }
        guard key.modifierFlags.isDisjoint(with: [.command, .control, .alternate, .shift]) else { return false }
        if let direction = arrowDirection(for: key.keyCode) {
            return moveFocus(direction)
        }
        if key.keyCode == .keyboardReturnOrEnter || key.keyCode == .keypadEnter {
            guard let current = activeFocusedID ?? config.focusedClip,
                  config.indexByID[current] != nil else { return false }
            config.onCopyFocused(current)
            return true
        }
        if key.keyCode == .keyboardSpacebar {
            guard let current = activeFocusedID ?? config.focusedClip,
                  config.indexByID[current] != nil,
                  !config.library.isSelecting else { return false }
            config.onOpenFocused(current)
            return true
        }
        return false
    }

    func arrowDirection(for code: UIKeyboardHIDUsage) -> GridFocusMove.Direction? {
        switch code {
        case .keyboardUpArrow: .up
        case .keyboardDownArrow: .down
        case .keyboardLeftArrow: config.layoutDirection == .rightToLeft ? .forward : .back
        case .keyboardRightArrow: config.layoutDirection == .rightToLeft ? .back : .forward
        default: nil
        }
    }

    private func moveFocus(_ direction: GridFocusMove.Direction) -> Bool {
        guard let current = activeFocusedID ?? config.focusedClip,
              let index = config.indexByID[current],
              let collectionView else { return false }
        let columns = currentLayoutMetrics(in: collectionView).columns
        guard let next = GridFocusMove.target(
            from: index, count: config.ids.count, columns: columns, moving: direction
        ) else { return false }
        let nextID = config.ids[next]
        let nextIndexPath = dataSourceIndexPath(for: nextID) ?? IndexPath(item: next, section: 0)
        activeFocusedID = nextID
        preferredFocusedIndexPath = nextIndexPath
        pendingFocusIndexPath = collectionView.cellForItem(at: nextIndexPath) == nil ? nextIndexPath : nil
        config.onFocusChange(nextID)
        scrollToFocusedIfNeeded(nextID, in: collectionView)
        if pendingFocusIndexPath == nil {
            collectionView.setNeedsFocusUpdate()
            collectionView.updateFocusIfNeeded()
        }
        return true
    }

    // MARK: - UICollectionViewDropDelegate (Manual Collection Reorder)

    func collectionView(_: UICollectionView, canHandle session: any UIDropSession) -> Bool {
        guard session.localDragSession != nil,
              let collectionID = config.reorderableCollectionID,
              !config.appState.isHistoryLockedNow(),
              !config.appState.secretReveal.isContentCovered,
              !LockedCollections.current().contains(collectionID),
              config.library.draggingClipIDs.count <= 1 else { return false }
        return session.hasItemsConforming(toTypeIdentifiers: [ClipDrag.clipIDType.identifier])
    }

    func collectionView(
        _ collectionView: UICollectionView,
        dropSessionDidUpdate session: any UIDropSession,
        withDestinationIndexPath _: IndexPath?
    )
    -> UICollectionViewDropProposal {
        guard let target = resolveDropTarget(in: collectionView, session: session) else {
            config.reorderDrop.clear()
            return UICollectionViewDropProposal(operation: .cancel)
        }
        config.reorderDrop.update(itemID: target.itemID, side: target.side)
        return UICollectionViewDropProposal(operation: .move)
    }

    func collectionView(_: UICollectionView, dropSessionDidExit _: any UIDropSession) {
        config.reorderDrop.clear()
    }

    func collectionView(_: UICollectionView, dropSessionDidEnd _: any UIDropSession) {
        config.reorderDrop.clear()
    }

    func collectionView(
        _ collectionView: UICollectionView,
        performDropWith coordinator: any UICollectionViewDropCoordinator
    ) {
        defer {
            config.reorderDrop.clear()
            config.library.clearDrag()
        }
        let providers = coordinator.session.items.map(\.itemProvider)
        guard let collectionID = config.reorderableCollectionID,
              let target = resolveDropTarget(in: collectionView, session: coordinator.session),
              ClipDrag.isOwnDrag(providers) else { return }
        let appState = config.appState
        let library = config.library
        let reorderDrop = config.reorderDrop
        Task { @MainActor in
            let sources = await ClipDrag.clipIDs(in: providers)
            guard sources.count == 1, let source = sources.first,
                  source != target.itemID,
                  !appState.isHistoryLockedNow(),
                  !appState.secretReveal.isContentCovered,
                  !LockedCollections.current().contains(collectionID),
                  library.collectionIDForReordering == collectionID else { return }
            if appState.reorderCollectionClip(source, relativeTo: target.itemID, side: target.side, in: library) {
                reorderDrop.commitCount &+= 1
            }
        }
    }

    private func resolveDropTarget(
        in collectionView: UICollectionView,
        session: any UIDropSession
    )
    -> CollectionGridDropResolver.Target? {
        guard session.localDragSession != nil,
              let collectionID = config.reorderableCollectionID,
              !config.appState.isHistoryLockedNow(),
              !config.appState.secretReveal.isContentCovered,
              !LockedCollections.current().contains(collectionID),
              config.library.draggingClipIDs.count <= 1 else { return nil }
        let location = session.location(in: collectionView)
        if let indexPath = collectionView.indexPathForItem(at: location),
           let attrs = collectionView.layoutAttributesForItem(at: indexPath),
           let targetID = dataSourceItemIdentifier(for: indexPath)
        {
            guard targetID != config.library.draggingClipID else { return nil }
            let localX = location.x - attrs.frame.minX
            let logicalX = config.layoutDirection == .rightToLeft ? attrs.frame.width - localX : localX
            let side = CollectionReorder.Side.at(x: logicalX, width: attrs.frame.width)
            return .init(itemID: targetID, side: side)
        }
        let metrics = currentLayoutMetrics(in: collectionView)
        let leadingOffset = collectionView.adjustedContentInset.left + CardGridLayout.margin
        let gridPoint = CGPoint(x: location.x - leadingOffset, y: location.y - 8)
        guard let resolved = CollectionGridDropResolver.target(
            at: gridPoint,
            ids: appliedIDs,
            metrics: .init(
                columns: metrics.columns,
                cardWidth: metrics.cardWidth,
                cardHeight: metrics.cardHeight,
                layoutDirection: config.layoutDirection
            )
        ), resolved.itemID != config.library.draggingClipID else { return nil }
        return resolved
    }

    // MARK: - Horizontal Swipe-to-Select & Auto-Scroll

    private func canDragSelect() -> Bool {
        config.library.isSelecting
            && !config.appState.isHistoryLockedNow()
            && !isCurrentScopeLocked()
            && !LibraryQuickCopy.hasModalPresentation(library: config.library, appState: config.appState)
    }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard canDragSelect(),
              let pan = gestureRecognizer as? UIPanGestureRecognizer,
              let collectionView else { return false }
        let velocity = pan.velocity(in: collectionView)
        guard abs(velocity.x) > abs(velocity.y) * 1.5, abs(velocity.x) > 20 else { return false }
        let point = pan.location(in: collectionView)
        return cardIndex(at: point, in: collectionView, allowsGutter: false) != nil
    }

    func gestureRecognizer(
        _: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith _: UIGestureRecognizer
    )
    -> Bool {
        false
    }

    @objc
    func handleHorizontalSelectPan(_ pan: UIPanGestureRecognizer) {
        guard canDragSelect(), let collectionView else {
            resetDragSelect()
            return
        }
        let point = pan.location(in: collectionView)
        switch pan.state {
        case .began:
            guard let startIndex = cardIndex(at: point, in: collectionView, allowsGutter: false),
                  appliedIDs.indices.contains(startIndex) else
            {
                resetDragSelect()
                return
            }
            anchorIndex = startIndex
            lastAppliedIndex = startIndex
            baseSelection = config.library.selectedClipIDs
            dragSelecting = !baseSelection.contains(appliedIDs[startIndex])
            selectionFeedback.prepare()
            config.library.applyDragSelection(
                fromIndex: startIndex,
                toIndex: startIndex,
                in: appliedIDs,
                baseSelection: baseSelection,
                selecting: dragSelecting
            )
            selectionFeedback.selectionChanged()
            updateDragSelectAutoScroll(for: pan, in: collectionView)

        case .changed:
            updateDragSelectAutoScroll(for: pan, in: collectionView)
            guard let anchor = anchorIndex else { return }
            applyDragSelection(at: point, anchor: anchor, in: collectionView)

        case .ended, .cancelled, .failed:
            resetDragSelect()

        default:
            break
        }
    }

    func resetDragSelect() {
        stopDragSelectAutoScroll()
        lastViewportPoint = nil
        anchorIndex = nil
        lastAppliedIndex = nil
        baseSelection = []
    }

    private func stopDragSelectAutoScroll() {
        autoScrollDisplayLink?.invalidate()
        autoScrollDisplayLink = nil
        lastAutoScrollTimestamp = nil
        currentAutoScrollVelocity = 0
    }

    private func cardIndex(at point: CGPoint, in collectionView: UICollectionView, allowsGutter: Bool) -> Int? {
        if let indexPath = collectionView.indexPathForItem(at: point),
           appliedIDs.indices.contains(indexPath.item)
        {
            return indexPath.item
        }
        guard allowsGutter else { return nil }
        let metrics = currentLayoutMetrics(in: collectionView)
        let totalWidth = CGFloat(metrics.columns) * metrics.cardWidth
            + CGFloat(max(0, metrics.columns - 1)) * CardGridLayout.spacing
        let rawX = point.x - (collectionView.adjustedContentInset.left + CardGridLayout.margin)
        let logicalX = config.layoutDirection == .rightToLeft ? totalWidth - rawX : rawX
        return CardGridLayout.cardIndex(
            at: CGPoint(x: logicalX, y: point.y - 8),
            itemCount: appliedIDs.count,
            columns: metrics.columns,
            cardWidth: metrics.cardWidth,
            cardHeight: metrics.cardHeight,
            allowsGutter: true
        )
    }

    private func applyDragSelection(at point: CGPoint, anchor: Int, in collectionView: UICollectionView) {
        guard let currentIndex = cardIndex(at: point, in: collectionView, allowsGutter: true),
              currentIndex != lastAppliedIndex else { return }
        lastAppliedIndex = currentIndex
        config.library.applyDragSelection(
            fromIndex: anchor,
            toIndex: currentIndex,
            in: appliedIDs,
            baseSelection: baseSelection,
            selecting: dragSelecting
        )
        selectionFeedback.selectionChanged()
    }

    private func updateDragSelectAutoScroll(for pan: UIPanGestureRecognizer, in collectionView: UICollectionView) {
        guard let viewportView = collectionView.superview else {
            stopDragSelectAutoScroll()
            return
        }
        let touchPoint = pan.location(in: viewportView)
        lastViewportPoint = touchPoint
        let visibleMinY = collectionView.frame.minY + collectionView.adjustedContentInset.top
        let visibleMaxY = collectionView.frame.maxY - collectionView.adjustedContentInset.bottom
        let velocity = CardGridLayout.edgeAutoScrollVelocity(
            touchY: touchPoint.y,
            visibleMinY: visibleMinY,
            visibleMaxY: visibleMaxY
        )
        currentAutoScrollVelocity = velocity
        guard velocity != 0 else {
            stopDragSelectAutoScroll()
            return
        }
        if autoScrollDisplayLink == nil {
            lastAutoScrollTimestamp = nil
            let proxy = AutoScrollDisplayLinkProxy(self)
            let link = CADisplayLink(target: proxy, selector: #selector(AutoScrollDisplayLinkProxy.tick(_:)))
            link.add(to: .main, forMode: .common)
            autoScrollDisplayLink = link
        }
    }

    func handleAutoScrollTick(_ link: CADisplayLink) {
        guard canDragSelect(),
              let anchor = anchorIndex,
              let collectionView,
              let viewportView = collectionView.superview,
              let viewportPoint = lastViewportPoint,
              currentAutoScrollVelocity != 0 else
        {
            stopDragSelectAutoScroll()
            return
        }
        let dt: CGFloat = if let previous = lastAutoScrollTimestamp {
            min(1.0 / 20.0, max(0, CGFloat(link.timestamp - previous)))
        } else {
            1.0 / 60.0
        }
        lastAutoScrollTimestamp = link.timestamp

        let minY = -collectionView.adjustedContentInset.top
        let maxY = max(
            minY,
            collectionView.contentSize.height - collectionView.bounds.height
                + collectionView.adjustedContentInset.bottom
        )
        let nextY = min(max(collectionView.contentOffset.y + currentAutoScrollVelocity * dt, minY), maxY)
        guard abs(nextY - collectionView.contentOffset.y) >= 0.25 else {
            stopDragSelectAutoScroll()
            return
        }
        collectionView.contentOffset.y = nextY
        let gridPoint = collectionView.convert(viewportPoint, from: viewportView)
        applyDragSelection(at: gridPoint, anchor: anchor, in: collectionView)
    }
}
