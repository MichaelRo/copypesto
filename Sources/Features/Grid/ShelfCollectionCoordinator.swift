// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SwiftData
import SwiftUI

/// Coordinator owning the `NSCollectionViewDiffableDataSource`, scroll/bounds observers, pagination triggers, and
/// `NSCollectionViewPrefetching` thumbnail pre-warming for `ShelfCollectionView` (P2-2).
@MainActor
final class ShelfCollectionCoordinator: NSObject, NSCollectionViewDelegate {
    let shared: ShelfCardSharedContext
    let scrollTrigger: ShelfScrollTrigger
    let modelContainer: ModelContainer
    weak var scrollView: ShelfRailScrollView?
    weak var collectionView: ShelfRailCollectionView?
    weak var flowLayout: NSCollectionViewFlowLayout?
    var dataSource: NSCollectionViewDiffableDataSource<Int, UUID>?

    var onLiveScrollChanged: ((Bool) -> Void)?
    var onNeedsMoreItems: (() -> Void)?

    var items: [ClipboardItem] = []
    var itemIDs: [UUID] = []
    var itemByID: [UUID: ClipboardItem] = [:]
    var indexByID: [UUID: Int] = [:]
    var lastListingVersion: UInt64?
    var lastItemCount = -1
    var lastState: ShelfCollectionView.SnapshotState?
    var configuredInCurrentPass: Set<ObjectIdentifier> = []
    /// True only inside `applyStructuralDiff`, so `willDisplay` is skipped for the cells that pass already configured
    /// and never for a later scroll-in.
    var isApplyingStructuralPass = false
    /// The last state a reconfigure or structural diff ran for, so a pass skipped while a filter relist is pending is
    /// caught up by the next one instead of being lost.
    var lastReconfiguredState: ShelfCollectionView.SnapshotState?
    var lastCardSize: CGSize = .zero
    var lastRTL = false
    var lastScrollToStartToken = -1
    var lastScrollRequestToken: UUID?
    var pendingScrollToStart = false
    var pendingScrollRequest: ShelfScrollRequest?
    var lastPaginationTriggerCount = -1
    var paginationTask: Task<Void, Never>?
    var observers: [any NSObjectProtocol] = []
    var prefetchTasks: [UUID: (token: UUID, task: Task<Void, Never>)] = [:]
    /// Weak set of every `ShelfCollectionItem` configured by this coordinator (including offscreen cells inside
    /// `preparedContentRect`) so History Lock, empty transitions, and `teardown()` clear all of them (ADR 0003).
    let configuredCells = NSHashTable<ShelfCollectionItem>.weakObjects()
    var scrollReport = ScrollReport()
    let isRecordingScroll: Bool = {
        let configuration = RuntimeConfiguration.current
        return configuration.recordsPerfTimeline || configuration.usesRealPasteboard
    }()

    init(
        shared: ShelfCardSharedContext,
        scrollTrigger: ShelfScrollTrigger,
        modelContainer: ModelContainer
    ) {
        self.shared = shared
        self.scrollTrigger = scrollTrigger
        self.modelContainer = modelContainer
    }

    isolated deinit {
        for token in observers {
            NotificationCenter.default.removeObserver(token)
        }
        observers.removeAll()
        paginationTask?.cancel()
        for entry in prefetchTasks.values {
            entry.task.cancel()
        }
        prefetchTasks.removeAll()
    }

    func attach(
        scrollView: ShelfRailScrollView,
        collectionView: ShelfRailCollectionView,
        layout: NSCollectionViewFlowLayout
    ) {
        self.scrollView = scrollView
        self.collectionView = collectionView
        flowLayout = layout
        collectionView.delegate = self
        collectionView.prefetchDataSource = self
        scrollView.contentWidthProvider = { [weak self] in
            self?.currentDocumentWidth() ?? 0
        }
        scrollView.onLayoutSizeChanged = { [weak self] in
            self?.handleViewportResized()
        }

        dataSource = NSCollectionViewDiffableDataSource<Int, UUID>(
            collectionView: collectionView
        ) { [weak self] cv, indexPath, id in
            let raw = cv.makeItem(withIdentifier: ShelfCollectionItem.reuseIdentifier, for: indexPath)
            guard let cell = raw as? ShelfCollectionItem else { return raw }
            self?.configure(cell: cell, id: id, index: indexPath.item)
            return cell
        }

        let center = NotificationCenter.default
        observers.append(center.addObserver(
            forName: NSScrollView.willStartLiveScrollNotification,
            object: scrollView,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.handleLiveScroll(started: true) }
        })
        observers.append(center.addObserver(
            forName: NSScrollView.didEndLiveScrollNotification,
            object: scrollView,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.handleLiveScroll(started: false) }
        })
        observers.append(center.addObserver(
            forName: NSView.boundsDidChangeNotification,
            object: scrollView.contentView,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.handleBoundsChanged() }
        })
    }

    func teardown() {
        for token in observers {
            NotificationCenter.default.removeObserver(token)
        }
        observers.removeAll()
        paginationTask?.cancel()
        paginationTask = nil
        cancelAllPrefetches()
        onLiveScrollChanged = nil
        onNeedsMoreItems = nil
        clearAllConfiguredCells()
        items = []
        itemIDs = []
        itemByID = [:]
        indexByID = [:]
        lastListingVersion = nil
        lastItemCount = -1
        lastState = nil
        configuredInCurrentPass.removeAll()
        isApplyingStructuralPass = false
        lastReconfiguredState = nil
        pendingScrollRequest = nil
        pendingScrollToStart = false
        shared.clearClosures()
        dataSource = nil
    }

    func apply(
        state: ShelfCollectionView.SnapshotState,
        scrollView: ShelfRailScrollView,
        collectionView: ShelfRailCollectionView
    ) {
        let previousState = lastState
        let oldCardWidth = lastCardSize.width
        let oldLeadingOffset: CGFloat? = if state.isRTL, !itemIDs.isEmpty, scrollView.contentView.bounds.width > 0 {
            ShelfRailGeometry.leadingOffset(
                documentWidth: ShelfRailGeometry.contentWidth(
                    itemCount: itemIDs.count,
                    cardWidth: oldCardWidth > 0 ? oldCardWidth : state.cardSize.width,
                    viewportWidth: scrollView.contentView.bounds.width
                ),
                visibleRect: scrollView.contentView.bounds,
                isRTL: true
            )
        } else {
            nil
        }
        lastState = state

        let sizeChanged = applyChromeAndLayout(state: state, scrollView: scrollView, collectionView: collectionView)
        let rtlChanged = lastRTL != state.isRTL
        lastRTL = state.isRTL

        if state.isHistoryLocked || state.isHidden || state.isPrivacyBlurred || !state.isHostVisible {
            cancelAllPrefetches()
        }
        let resolved = resolveItemChanges(state: state, previousState: previousState)
        if state.isHistoryLocked || resolved.newIDs.isEmpty {
            pendingScrollRequest = nil
            clearAllConfiguredCells()
        }

        let wasEmpty = itemIDs.isEmpty
        if resolved.itemsChanged {
            applyStructuralDiff(
                newIDs: resolved.newIDs,
                wasEmpty: wasEmpty,
                preservedRTLLeadingOffset: (state.isRTL && !wasEmpty && !resolved.newIDs.isEmpty) ? oldLeadingOffset :
                    nil,
                state: state
            )
        } else if !state.isFilterPending,
                  needsVisibleReconfigure(from: lastReconfiguredState, to: state) || sizeChanged
        {
            lastReconfiguredState = state
            if !resolved.sameListing {
                itemByID = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            }
            reconfigureVisibleCells(in: collectionView)
            if sizeChanged {
                adjustScrollAfterResize(
                    oldLeadingOffset: oldLeadingOffset, isEmpty: resolved.newIDs.isEmpty,
                    isRTL: state.isRTL, scrollView: scrollView
                )
            }
        }

        applyScrollCommands(
            state: state,
            rtlChanged: rtlChanged,
            becameNonEmpty: wasEmpty && !resolved.newIDs.isEmpty,
            scrollView: scrollView
        )
    }

    private struct ResolvedItems {
        let newIDs: [UUID]
        let sameListing: Bool
        let itemsChanged: Bool
    }

    private func resolveItemChanges(
        state: ShelfCollectionView.SnapshotState,
        previousState: ShelfCollectionView.SnapshotState?
    )
    -> ResolvedItems {
        let sameListing = state.listingVersion != 0
            && state.listingVersion == lastListingVersion
            && state.items.count == lastItemCount
            && previousState?.isHistoryLocked == state.isHistoryLocked
        if sameListing {
            return ResolvedItems(newIDs: itemIDs, sameListing: true, itemsChanged: false)
        }
        let deduped = Self.deduplicatedItems(state.items)
        lastListingVersion = state.listingVersion
        lastItemCount = state.items.count
        items = deduped.items
        return ResolvedItems(newIDs: deduped.ids, sameListing: false, itemsChanged: deduped.ids != itemIDs)
    }

    private func adjustScrollAfterResize(
        oldLeadingOffset: CGFloat?, isEmpty: Bool, isRTL: Bool, scrollView: ShelfRailScrollView
    ) {
        if isRTL, let oldLeadingOffset, !isEmpty {
            restoreRTLLeadingOffset(oldLeadingOffset, scrollView: scrollView)
        } else {
            clampScrollOffsetIfNeeded(scrollView: scrollView, isRTL: isRTL)
        }
    }

    // MARK: - NSCollectionViewDelegate

    func collectionView(
        _: NSCollectionView,
        willDisplay item: NSCollectionViewItem,
        forRepresentedObjectAt indexPath: IndexPath
    ) {
        guard let cell = item as? ShelfCollectionItem,
              !configuredInCurrentPass.contains(ObjectIdentifier(cell)),
              let id = dataSource?.itemIdentifier(for: indexPath)
              ?? (itemIDs.indices.contains(indexPath.item) ? itemIDs[indexPath.item] : nil),
              let index = indexByID[id] else { return }
        configure(cell: cell, id: id, index: index)
    }

    func collectionView(
        _: NSCollectionView,
        didEndDisplaying _: NSCollectionViewItem,
        forRepresentedObjectAt _: IndexPath
    ) {
        // Keep prepared offscreen cells warm across small scrolls; `prepareForReuse()` and `clearAllConfiguredCells()`
        // wipe cell state on recycle, History Lock, empty, and teardown.
    }

    // MARK: - Apply helpers

    private static func deduplicatedItems(_ source: [ClipboardItem]) -> (items: [ClipboardItem], ids: [UUID]) {
        var seen: Set<UUID> = []
        seen.reserveCapacity(source.count)
        var uniqueItems: [ClipboardItem] = []
        var uniqueIDs: [UUID] = []
        uniqueItems.reserveCapacity(source.count)
        uniqueIDs.reserveCapacity(source.count)
        for item in source where seen.insert(item.id).inserted {
            uniqueItems.append(item)
            uniqueIDs.append(item.id)
        }
        return (uniqueItems, uniqueIDs)
    }

    func clearAllConfiguredCells() {
        for cell in configuredCells.allObjects {
            cell.clear()
        }
        if let collectionView {
            for visible in collectionView.visibleItems() {
                (visible as? ShelfCollectionItem)?.clear()
            }
        }
    }

    private func applyChromeAndLayout(
        state: ShelfCollectionView.SnapshotState,
        scrollView: ShelfRailScrollView,
        collectionView: ShelfRailCollectionView
    )
    -> Bool {
        scrollView.setAccessibilityValue(CountText.clips(state.totalCount))
        if scrollView.isHidden != state.isHidden {
            scrollView.isHidden = state.isHidden
        }
        let direction: NSUserInterfaceLayoutDirection = state.isRTL ? .rightToLeft : .leftToRight
        if scrollView.userInterfaceLayoutDirection != direction {
            scrollView.userInterfaceLayoutDirection = direction
            collectionView.userInterfaceLayoutDirection = direction
        }
        guard lastCardSize != state.cardSize, let flowLayout else { return false }
        lastCardSize = state.cardSize
        flowLayout.itemSize = CGSize(
            width: state.cardSize.width,
            height: state.cardSize.height + ShelfHeight.liftRoom
        )
        flowLayout.invalidateLayout()
        return true
    }

    private func applyStructuralDiff(
        newIDs: [UUID],
        wasEmpty: Bool,
        preservedRTLLeadingOffset: CGFloat?,
        state: ShelfCollectionView.SnapshotState
    ) {
        guard let scrollView, let collectionView else { return }
        itemIDs = newIDs
        itemByID = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        indexByID = Dictionary(
            newIDs.enumerated().map { ($1, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        lastPaginationTriggerCount = -1
        cancelRemovedPrefetches()

        var snapshot = NSDiffableDataSourceSnapshot<Int, UUID>()
        snapshot.appendSections([0])
        snapshot.appendItems(newIDs, toSection: 0)
        let animate = state.shouldAnimateDiff && !wasEmpty && !newIDs.isEmpty
            && Motion.animation(.pestoMove) != nil
        configuredInCurrentPass.removeAll(keepingCapacity: true)
        isApplyingStructuralPass = true
        dataSource?.apply(snapshot, animatingDifferences: animate)
        if !newIDs.isEmpty {
            reconfigureVisibleCells(in: collectionView, skipping: configuredInCurrentPass)
        }
        isApplyingStructuralPass = false
        configuredInCurrentPass.removeAll(keepingCapacity: true)
        lastReconfiguredState = state
        if let preservedRTLLeadingOffset {
            restoreRTLLeadingOffset(preservedRTLLeadingOffset, scrollView: scrollView)
        } else {
            clampScrollOffsetIfNeeded(scrollView: scrollView, isRTL: state.isRTL)
        }
    }

    private func needsVisibleReconfigure(
        from old: ShelfCollectionView.SnapshotState?,
        to new: ShelfCollectionView.SnapshotState
    )
    -> Bool {
        guard let old else { return true }
        return old.visualRevision != new.visualRevision
            || old.selection != new.selection
            || old.flashedID != new.flashedID
            || old.suggestedID != new.suggestedID
            || old.revealedCoverIDs != new.revealedCoverIDs
            || old.revealedSecretIDs != new.revealedSecretIDs
            || old.isHistoryLocked != new.isHistoryLocked
            || old.isPrivacyBlurred != new.isPrivacyBlurred
    }

    func reconfigureVisibleCells(
        in collectionView: ShelfRailCollectionView,
        skipping alreadyConfigured: Set<ObjectIdentifier> = []
    ) {
        var reconfigured = alreadyConfigured
        for indexPath in collectionView.indexPathsForVisibleItems() {
            let id = dataSource?.itemIdentifier(for: indexPath)
                ?? (itemIDs.indices.contains(indexPath.item) ? itemIDs[indexPath.item] : nil)
            guard let id,
                  let index = indexByID[id],
                  let cell = collectionView.item(at: indexPath) as? ShelfCollectionItem else { continue }
            let key = ObjectIdentifier(cell)
            guard !reconfigured.contains(key) else { continue }
            reconfigured.insert(key)
            configure(cell: cell, id: id, index: index)
        }
        // In small rails (<= 30 items, prepared across the full strip for VoiceOver and UI tests), keep prepared
        // offscreen cells in sync when clips are pinned, marked, edited, or treated as secret.
        if itemIDs.count <= ShelfRailCollectionView.fullPrepareLimit {
            for cell in configuredCells.allObjects where !reconfigured.contains(ObjectIdentifier(cell)) {
                guard let id = cell.cellModel?.item?.id, let index = indexByID[id] else { continue }
                configure(cell: cell, id: id, index: index)
            }
        }
    }

    func configure(cell: ShelfCollectionItem, id: UUID, index: Int) {
        configuredCells.add(cell)
        if isApplyingStructuralPass { configuredInCurrentPass.insert(ObjectIdentifier(cell)) }
        guard let state = lastState, !state.isHistoryLocked, let item = itemByID[id] else {
            cell.clear()
            return
        }
        let config = ShelfCardCellModel.Configuration(
            item: item,
            index: index,
            pickNumber: state.selection.number(of: id),
            hasSelection: !state.selection.isEmpty,
            isFlashing: state.flashedID == id,
            isSuggested: state.suggestedID == id,
            revealedFromOutside: state.revealedCoverIDs.contains(id),
            secretRevealedFromOutside: state.revealedSecretIDs.contains(id),
            drawnStateHash: ShelfCardCellModel.cellDrawnHash(of: item)
        )
        cell.configure(with: config, shared: shared)
    }
}
