// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI
import UIKit

/// Owns the `UICollectionViewDiffableDataSource`, bounded privacy-gated thumbnail prefetching, scroll velocity/phase
/// reporting, pull-to-refresh, and cell-state pool lifecycle for `LibraryCollectionView` (P2-1).
@MainActor
final class LibraryCollectionCoordinator: NSObject {
    var config: LibraryCollectionView.Configuration
    let sharedContext: LibraryCellSharedContext

    weak var collectionView: LibraryClipCollectionView?
    private var dataSource: UICollectionViewDiffableDataSource<Int, UUID>?
    private var refreshControl: UIRefreshControl?
    private var refreshTask: Task<Void, Never>?
    private var refreshToken: UInt64 = 0
    private let trackedCells = NSHashTable<LibraryGridCell>.weakObjects()
    var prefetchTasks: [UUID: (token: UInt64, task: Task<Void, Never>)] = [:]
    var nextPrefetchToken: UInt64 = 0
    let velocityTracker = ScrollDecodeLimiter.VelocityTracker()
    var lastVelocitySampleY: CGFloat?

    var appliedIDs: [UUID] = []
    private var lastSourceIDsBuffer: UnsafePointer<UUID>?
    private var lastSourceIDsCount = -1
    private var lastScope: LibraryScope?
    private var lastScrollToTopToken = 0
    private var lastScrollToTopRequest = 0
    private var lastTypeSize: DynamicTypeSize
    private var hasRestoredAnchor = false
    var isScrolledDownCached = false

    // Focus & horizontal drag-select state (managed by `+Gestures.swift`).
    var preferredFocusedIndexPath: IndexPath?
    var pendingFocusIndexPath: IndexPath?
    var activeFocusedID: UUID?
    var panGesture: UIPanGestureRecognizer?
    var anchorIndex: Int?
    var lastAppliedIndex: Int?
    var baseSelection: Set<UUID> = []
    var dragSelecting = true
    let selectionFeedback = UISelectionFeedbackGenerator()
    var autoScrollDisplayLink: CADisplayLink?
    var lastAutoScrollTimestamp: CFTimeInterval?
    var lastViewportPoint: CGPoint?
    var currentAutoScrollVelocity: CGFloat = 0

    init(config: LibraryCollectionView.Configuration) {
        self.config = config
        lastTypeSize = config.typeSize
        lastScrollToTopToken = config.scrollToTopToken
        lastScrollToTopRequest = config.scrollToTopRequest
        sharedContext = LibraryCellSharedContext(
            appState: config.appState,
            library: config.library,
            reorderDrop: config.reorderDrop,
            environment: config.environment,
            minute: config.minute,
            collections: config.collections
        )
        super.init()
    }

    func makeCollectionView() -> LibraryClipCollectionView {
        let layout = LibraryCollectionLayout.makeLayout { [weak self] in
            self?.config.typeSize ?? .large
        }
        let view = LibraryClipCollectionView(frame: .zero, collectionViewLayout: layout)
        view.backgroundColor = .clear
        view.alwaysBounceVertical = true
        view.alwaysBounceHorizontal = false
        view.showsHorizontalScrollIndicator = false
        view.keyboardDismissMode = .onDrag
        view.allowsFocus = true
        view.accessibilityIdentifier = MobileAccessibilityID.clipGrid
        view.delegate = self
        view.prefetchDataSource = self
        view.dropDelegate = self

        let refresh = UIRefreshControl()
        refresh.addTarget(self, action: #selector(handlePullToRefresh), for: .valueChanged)
        view.refreshControl = refresh
        refreshControl = refresh

        let pan = UIPanGestureRecognizer(target: self, action: #selector(handleHorizontalSelectPan(_:)))
        pan.delegate = self
        pan.maximumNumberOfTouches = 1
        pan.cancelsTouchesInView = false
        pan.isEnabled = config.library.isSelecting
        view.addGestureRecognizer(pan)
        panGesture = pan

        view.onLayoutWidthChange = { [weak self, weak view] _ in
            guard let self, let view else { return }
            self.handleLayoutWidthChanged(in: view)
        }
        view.onKeyPressEvent = { [weak self] key in
            self?.handleKeyPress(key) ?? false
        }

        let registration = UICollectionView.CellRegistration<LibraryGridCell, UUID> { [weak self] cell, _, id in
            guard let self else { return }
            self.trackedCells.add(cell)
            cell.configureHostIfNeeded(shared: self.sharedContext)
            self.configureCell(cell, for: id)
        }
        dataSource = UICollectionViewDiffableDataSource<Int, UUID>(
            collectionView: view
        ) { collectionView, indexPath, id in
            collectionView.dequeueConfiguredReusableCell(using: registration, for: indexPath, item: id)
        }

        collectionView = view
        return view
    }

    func update(collectionView: LibraryClipCollectionView, config: LibraryCollectionView.Configuration) {
        let previousConfig = self.config
        self.config = config
        self.collectionView = collectionView

        let isLocked = config.appState.isHistoryLockedNow() || isCurrentScopeLocked()
        let isCovered = config.appState.secretReveal.isContentCovered
        let isLockedOrEmpty = isLocked || config.ids.isEmpty
        let scopeChanged = lastScope.map { $0 != config.displayedScope } ?? false
        let nsfwChanged = config.nsfwMode != previousConfig.nsfwMode
        lastScope = config.displayedScope

        sharedContext.sync(
            environment: config.environment,
            minute: config.minute,
            collections: isLocked ? [] : config.collections
        )

        let semantic: UISemanticContentAttribute = config.layoutDirection == .rightToLeft
            ? .forceRightToLeft : .forceLeftToRight
        if collectionView.semanticContentAttribute != semantic {
            collectionView.semanticContentAttribute = semantic
        }

        if config.scenePhase != .active {
            endScrollTracking()
        }

        panGesture?.isEnabled = config.library.isSelecting && !isLocked
        if !config.library.isSelecting || isLocked { resetDragSelect() }

        if config.typeSize != lastTypeSize {
            lastTypeSize = config.typeSize
            collectionView.collectionViewLayout.invalidateLayout()
        }

        if isLockedOrEmpty || isCovered || scopeChanged || nsfwChanged {
            cancelAllPrefetches()
        }
        if isLockedOrEmpty {
            clearAllTrackedCells()
        }

        let targetIDs = isLocked ? [] : config.ids
        let (deduped, idsChanged) = applySnapshotIfNeeded(ids: targetIDs, scopeChanged: scopeChanged)
        if config.focusedClip != previousConfig.focusedClip {
            activeFocusedID = config.focusedClip
        }
        if isLockedOrEmpty || scopeChanged || idsChanged {
            resetDragSelect()
            if isLockedOrEmpty || scopeChanged || (activeFocusedID.map { config.indexByID[$0] == nil } ?? false) {
                preferredFocusedIndexPath = nil
                pendingFocusIndexPath = nil
                activeFocusedID = nil
            }
        }
        if !isLockedOrEmpty {
            if isCovered || idsChanged || scopeChanged || nsfwChanged {
                clearOffscreenTrackedCells(in: collectionView)
            }
            refreshVisibleCells(in: collectionView)
        }

        syncScrollPosition(
            in: collectionView,
            previousFocusedClip: previousConfig.focusedClip,
            scopeChanged: scopeChanged,
            deduped: deduped
        )
    }

    func teardown(collectionView: LibraryClipCollectionView) {
        collectionView.cancelPendingLayoutNotifications()
        refreshToken &+= 1
        refreshTask?.cancel()
        refreshTask = nil
        refreshControl?.removeTarget(self, action: #selector(handlePullToRefresh), for: .valueChanged)
        refreshControl?.endRefreshing()
        refreshControl = nil
        collectionView.refreshControl = nil
        cancelAllPrefetches()
        resetDragSelect()
        endScrollTracking()
        config.reorderDrop.clear()
        clearAllTrackedCells()
        trackedCells.removeAllObjects()
        sharedContext.collections = []
        dataSource = nil
        collectionView.dataSource = nil
        collectionView.onLayoutWidthChange = nil
        collectionView.onKeyPressEvent = nil
        collectionView.delegate = nil
        collectionView.prefetchDataSource = nil
        collectionView.dropDelegate = nil
        if let pan = panGesture {
            collectionView.removeGestureRecognizer(pan)
            panGesture = nil
        }
    }

    isolated deinit {
        refreshTask?.cancel()
        for entry in prefetchTasks.values {
            entry.task.cancel()
        }
        prefetchTasks.removeAll()
        autoScrollDisplayLink?.invalidate()
        autoScrollDisplayLink = nil
        velocityTracker.reset()
        ScrollDecodeLimiter.shared.setScrolling(false)
        ScrollDecodeLimiter.shared.setScrollVelocity(0)
        for cell in trackedCells.allObjects {
            cell.cellState.clear()
        }
        sharedContext.collections = []
    }

    func isCurrentScopeLocked() -> Bool {
        guard case let .collection(id) = config.library.filter.scope else { return false }
        let locked = AppDefaults.store.value(for: Setting.lockedCollections)
        let lock = config.appState.secretReveal.collectionLock(locked: locked)
        return lock.isLocked(id) && !lock.isOpen(id)
    }

    func dataSourceItemIdentifier(for indexPath: IndexPath) -> UUID? {
        dataSource?.itemIdentifier(for: indexPath)
    }

    func dataSourceIndexPath(for id: UUID) -> IndexPath? {
        dataSource?.indexPath(for: id)
    }

    // MARK: - Cell configuration

    func currentLayoutMetrics(in collectionView: UICollectionView) -> LibraryCollectionLayout.Metrics {
        let insetWidth = collectionView.bounds.width
            - collectionView.adjustedContentInset.left
            - collectionView.adjustedContentInset.right
        let width: CGFloat = if insetWidth > 0 {
            insetWidth
        } else {
            collectionView.window?.windowScene?.screen.bounds.width ?? 375
        }
        return LibraryCollectionLayout.metrics(forContainerWidth: width, typeSize: config.typeSize)
    }

    private func applySnapshotIfNeeded(ids: [UUID], scopeChanged: Bool) -> (ids: [UUID], changed: Bool) {
        let bufferAddress = ids.withUnsafeBufferPointer { $0.baseAddress }
        if bufferAddress != nil, bufferAddress == lastSourceIDsBuffer, ids.count == lastSourceIDsCount {
            return (appliedIDs, false)
        }
        let deduped = deduplicated(ids)
        lastSourceIDsBuffer = bufferAddress
        lastSourceIDsCount = ids.count
        guard deduped != appliedIDs else { return (deduped, false) }
        let shouldAnimate = config.animatesChange
            && !config.suppressNextMoveAnimation
            && !scopeChanged
            && !Motion.reduceMotion
            && !appliedIDs.isEmpty
            && !deduped.isEmpty
        appliedIDs = deduped
        var snapshot = NSDiffableDataSourceSnapshot<Int, UUID>()
        snapshot.appendSections([0])
        snapshot.appendItems(deduped, toSection: 0)
        dataSource?.apply(snapshot, animatingDifferences: shouldAnimate)
        return (deduped, true)
    }

    private func syncScrollPosition(
        in collectionView: LibraryClipCollectionView,
        previousFocusedClip: UUID?,
        scopeChanged: Bool,
        deduped: [UUID]
    ) {
        let needsTopScroll = scopeChanged
            || config.scrollToTopToken != lastScrollToTopToken
            || config.scrollToTopRequest != lastScrollToTopRequest
        lastScrollToTopToken = config.scrollToTopToken
        lastScrollToTopRequest = config.scrollToTopRequest
        if needsTopScroll {
            scrollToTop(in: collectionView)
        } else if !hasRestoredAnchor, collectionView.bounds.width > 0, !deduped.isEmpty {
            restoreScrollAnchorIfNeeded(in: collectionView)
        }
        if previousFocusedClip != config.focusedClip, let focused = config.focusedClip {
            scrollToFocusedIfNeeded(focused, in: collectionView)
        }
    }

    private func handleLayoutWidthChanged(in collectionView: LibraryClipCollectionView) {
        refreshVisibleCells(in: collectionView)
        if !hasRestoredAnchor, !appliedIDs.isEmpty {
            restoreScrollAnchorIfNeeded(in: collectionView)
        }
    }

    private func refreshVisibleCells(in collectionView: UICollectionView) {
        for cell in collectionView.visibleCells {
            guard let gridCell = cell as? LibraryGridCell,
                  let indexPath = collectionView.indexPath(for: gridCell),
                  let id = dataSource?.itemIdentifier(for: indexPath) else { continue }
            configureCell(gridCell, for: id)
            if gridCell.cellState.item != nil, !gridCell.cellState.isDisplayed {
                gridCell.cellState.isDisplayed = true
            }
        }
    }

    func configureCell(_ cell: LibraryGridCell, for id: UUID) {
        guard !config.appState.isHistoryLockedNow(),
              !isCurrentScopeLocked(),
              let item = config.store.item(for: id),
              !item.isDeleted else
        {
            cell.cellState.clear()
            return
        }
        let metrics = collectionView.map(currentLayoutMetrics(in:))
            ?? LibraryCollectionLayout.metrics(forContainerWidth: 375, typeSize: config.typeSize)
        let reorderContext: ClipCard.ReorderContext? = config.reorderableCollectionID.flatMap { collectionID in
            guard let index = config.indexByID[id] else { return nil }
            return ClipCard.ReorderContext(
                collectionID: collectionID,
                earlierID: index > 0 ? config.ids[index - 1] : nil,
                laterID: index + 1 < config.ids.count ? config.ids[index + 1] : nil
            )
        }
        let key = LibraryCellRenderKey(
            id: id,
            width: metrics.cardWidth,
            height: metrics.compactHeight,
            isFocused: config.focusedClip == id,
            collectionBadge: item.collectionID.flatMap { config.badgesByID[$0] },
            nsfwMode: config.nsfwMode,
            appearance: config.appearance,
            reorder: reorderContext,
            revision: ClipCard.Revision(item),
            showsReorderOverlay: config.reorderableCollectionID != nil
        )
        guard cell.cellState.lastRenderKey != key || cell.cellState.item !== item else { return }
        cell.cellState.apply(item: item, key: key)
    }

    private func clearAllTrackedCells() {
        for cell in trackedCells.allObjects {
            cell.cellState.clear()
        }
    }

    private func clearOffscreenTrackedCells(in collectionView: UICollectionView) {
        let visible = Set(collectionView.visibleCells.map(ObjectIdentifier.init))
        for cell in trackedCells.allObjects where !visible.contains(ObjectIdentifier(cell)) {
            cell.cellState.clear()
        }
    }

    private func deduplicated(_ ids: [UUID]) -> [UUID] {
        var seen: Set<UUID> = []
        seen.reserveCapacity(ids.count)
        return ids.filter { seen.insert($0).inserted }
    }

    // MARK: - Scrolling & Anchor Restoration

    private func scrollToTop(in collectionView: UICollectionView) {
        endScrollTracking()
        let targetY = -collectionView.adjustedContentInset.top
        let targetX = -collectionView.adjustedContentInset.left
        if abs(collectionView.contentOffset.y - targetY) > 0.5 || abs(collectionView.contentOffset.x - targetX) > 0.5 {
            collectionView.setContentOffset(CGPoint(x: targetX, y: targetY), animated: false)
        }
    }

    private func restoreScrollAnchorIfNeeded(in collectionView: UICollectionView) {
        guard !hasRestoredAnchor else { return }
        hasRestoredAnchor = true
        guard let anchor = config.library.scrollAnchor,
              let indexPath = dataSource?.indexPath(for: anchor.id) else { return }
        let targetScope = config.displayedScope
        Task { @MainActor [weak self, weak collectionView] in
            await Task.yield()
            guard let self, let collectionView,
                  self.config.displayedScope == targetScope,
                  self.config.library.scrollAnchor == anchor else { return }
            collectionView.layoutIfNeeded()
            if let attrs = collectionView.layoutAttributesForItem(at: indexPath) {
                let topInset = collectionView.adjustedContentInset.top
                let minY = -topInset
                let maxY = max(
                    minY,
                    collectionView.contentSize.height - collectionView.bounds.height
                        + collectionView.adjustedContentInset.bottom
                )
                let clampedY = min(max(attrs.frame.minY - topInset - 8, minY), maxY)
                let clampedX = -collectionView.adjustedContentInset.left
                collectionView.setContentOffset(CGPoint(x: clampedX, y: clampedY), animated: false)
            }
        }
    }

    func scrollToFocusedIfNeeded(_ id: UUID, in collectionView: UICollectionView) {
        guard let indexPath = dataSource?.indexPath(for: id),
              let attrs = collectionView.layoutAttributesForItem(at: indexPath) else { return }
        let topInset = collectionView.adjustedContentInset.top
        let bottomInset = collectionView.adjustedContentInset.bottom
        let visibleMinY = collectionView.contentOffset.y + topInset
        let visibleMaxY = collectionView.contentOffset.y + collectionView.bounds.height - bottomInset
        guard attrs.frame.minY < visibleMinY || attrs.frame.maxY > visibleMaxY else { return }
        let minY = -topInset
        let maxY = max(minY, collectionView.contentSize.height - collectionView.bounds.height + bottomInset)
        let targetY: CGFloat = attrs.frame.minY < visibleMinY
            ? attrs.frame.minY - topInset - 8
            : attrs.frame.maxY - (collectionView.bounds.height - bottomInset) + 8
        let clampedY = min(max(targetY, minY), maxY)
        let clampedX = -collectionView.adjustedContentInset.left
        collectionView.setContentOffset(CGPoint(x: clampedX, y: clampedY), animated: !Motion.reduceMotion)
    }

    // MARK: - Pull to Refresh

    @objc
    private func handlePullToRefresh() {
        refreshToken &+= 1
        let token = refreshToken
        refreshTask?.cancel()
        let onRefresh = config.onRefresh
        refreshTask = Task { @MainActor [weak self] in
            await onRefresh()
            guard !Task.isCancelled, let self, self.refreshToken == token else { return }
            self.refreshControl?.endRefreshing()
        }
    }
}

extension LibraryCollectionCoordinator: UIScrollViewDelegate, UICollectionViewDataSourcePrefetching {
    // MARK: - UIScrollViewDelegate

    func scrollViewWillBeginDragging(_: UIScrollView) {
        velocityTracker.isActivelyScrolling = true
        lastVelocitySampleY = nil
        ScrollDecodeLimiter.shared.setScrolling(true)
        ActivityGate.shared.noteActivity()
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        let adjustedY = scrollView.contentOffset.y + scrollView.adjustedContentInset.top
        let isDown = adjustedY > 40
        if isDown != isScrolledDownCached {
            isScrolledDownCached = isDown
            config.library.isScrolledDown = isDown
        }
        guard velocityTracker.isActivelyScrolling else { return }
        let currentY = scrollView.contentOffset.y
        if let lastY = lastVelocitySampleY, abs(currentY - lastY) < 24 { return }
        lastVelocitySampleY = currentY
        if let velocity = velocityTracker.sample(offset: currentY) {
            ScrollDecodeLimiter.shared.setScrollVelocity(velocity)
        }
    }

    func scrollViewDidEndDragging(_: UIScrollView, willDecelerate decelerate: Bool) {
        if !decelerate { endScrollTracking() }
    }

    func scrollViewDidEndDecelerating(_: UIScrollView) {
        endScrollTracking()
    }

    func scrollViewDidEndScrollingAnimation(_: UIScrollView) {
        endScrollTracking()
        if let pending = pendingFocusIndexPath, let collectionView,
           collectionView.cellForItem(at: pending) != nil
        {
            preferredFocusedIndexPath = pending
            collectionView.setNeedsFocusUpdate()
            collectionView.updateFocusIfNeeded()
        }
    }

    func scrollViewDidScrollToTop(_: UIScrollView) {
        endScrollTracking()
    }

    func endScrollTracking() {
        velocityTracker.reset()
        lastVelocitySampleY = nil
        ScrollDecodeLimiter.shared.setScrolling(false)
        ScrollDecodeLimiter.shared.setScrollVelocity(0)
    }

    // MARK: - UICollectionViewDataSourcePrefetching

    func collectionView(_: UICollectionView, prefetchItemsAt indexPaths: [IndexPath]) {
        guard !config.appState.isHistoryLockedNow(),
              !config.appState.secretReveal.isContentCovered,
              velocityTracker.lastVelocity <= ScrollDecodeLimiter.highVelocityThreshold else { return }
        let maxPrefetchInFlight = 4
        for indexPath in indexPaths {
            guard prefetchTasks.count < maxPrefetchInFlight,
                  let id = dataSource?.itemIdentifier(for: indexPath),
                  prefetchTasks[id] == nil else { continue }
            guard let candidate = prefetchEligibility(for: id) else { continue }
            if ThumbnailCache.shared.entry(for: id, byteSize: candidate.byteSize) != nil { continue }
            nextPrefetchToken &+= 1
            let token = nextPrefetchToken
            let container = config.appState.historyContainer
            let task = Task(priority: .utility) { @MainActor [weak self] in
                defer {
                    if self?.prefetchTasks[id]?.token == token {
                        self?.prefetchTasks.removeValue(forKey: id)
                    }
                }
                guard let self, !Task.isCancelled,
                      let preDecode = self.prefetchEligibility(for: id),
                      preDecode.byteSize == candidate.byteSize,
                      preDecode.contentHash == candidate.contentHash else { return }
                _ = await CardMedia.picture(
                    itemID: id,
                    byteSize: candidate.byteSize,
                    container: container,
                    maxPixel: CardMedia.cardPixel,
                    allowsBackdrop: true
                )
                guard !Task.isCancelled,
                      let postDecode = self.prefetchEligibility(for: id),
                      postDecode.byteSize == candidate.byteSize,
                      postDecode.contentHash == candidate.contentHash else
                {
                    ThumbnailCache.shared.remove(for: id)
                    return
                }
            }
            prefetchTasks[id] = (token, task)
        }
    }

    func collectionView(_: UICollectionView, cancelPrefetchingForItemsAt indexPaths: [IndexPath]) {
        for indexPath in indexPaths {
            guard let id = dataSource?.itemIdentifier(for: indexPath) else { continue }
            prefetchTasks.removeValue(forKey: id)?.task.cancel()
        }
    }

    func cancelAllPrefetches() {
        for entry in prefetchTasks.values {
            entry.task.cancel()
        }
        prefetchTasks.removeAll()
    }

    private struct PrefetchCandidate {
        let byteSize: Int
        let contentHash: String
    }

    /// 3-checkpoint live security gate before spawning, decoding, and retaining a prefetched thumbnail (ADR 0003).
    /// Never speculatively decrypts sensitive, NSFW, or always-covered media off-screen.
    private func prefetchEligibility(for id: UUID) -> PrefetchCandidate? {
        guard !config.appState.isHistoryLockedNow(),
              !config.appState.secretReveal.isContentCovered,
              let item = config.store.item(for: id),
              !item.isDeleted,
              item.type == .image,
              !item.analysisPending,
              item.sensitivityRaw == nil,
              !item.isNSFW,
              !item.isAlwaysCovered,
              config.appState.canUseBeforeExpiry(item) else { return nil }
        let selection = NSFWMode.Selection(
            displayModeRaw: AppDefaults.store.value(for: Setting.nsfwMode),
            strict: AppDefaults.store.value(for: Setting.skipSensitiveMedia)
        )
        let concealment = config.appState.secretReveal.concealment(for: item, nsfwMode: selection.displayMode)
        guard !concealment.isConcealed else { return nil }
        let activeCollectionID: UUID? = if case let .collection(cid) = config.library.filter.scope { cid } else { nil }
        let locked = AppDefaults.store.value(for: Setting.lockedCollections)
        let lock = config.appState.secretReveal.collectionLock(locked: locked)
        guard lock.admits(collectionID: item.collectionID, in: activeCollectionID) else { return nil }
        return PrefetchCandidate(byteSize: item.byteSize, contentHash: item.contentHash)
    }
}
