// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SwiftData
import SwiftUI

// MARK: - Prefetching & Scrolling

extension ShelfCollectionCoordinator: NSCollectionViewPrefetching {
    func collectionView(_: NSCollectionView, prefetchItemsAt indexPaths: [IndexPath]) {
        guard let state = lastState, state.isHostVisible, !state.isHistoryLocked, !state.isHidden else { return }
        if let maxIdx = indexPaths.map(\.item).max() {
            maybeTriggerPagination(visibleMaxIndex: maxIdx)
        }
        guard !state.isPrivacyBlurred, !shared.appState.isHistoryLockedNow() else { return }
        let targetPixel = min(480, max(320, Int((state.cardSize.width * 2).rounded())))
        for path in indexPaths where items.indices.contains(path.item) {
            prefetchThumbnailIfEligible(items[path.item], targetPixel: targetPixel)
        }
    }

    func collectionView(_: NSCollectionView, cancelPrefetchingForItemsAt indexPaths: [IndexPath]) {
        for path in indexPaths where itemIDs.indices.contains(path.item) {
            let id = itemIDs[path.item]
            prefetchTasks.removeValue(forKey: id)?.task.cancel()
        }
    }

    func applyScrollCommands(
        state: ShelfCollectionView.SnapshotState,
        rtlChanged: Bool,
        becameNonEmpty: Bool,
        scrollView: ShelfRailScrollView
    ) {
        if state.isRTL, rtlChanged || becameNonEmpty, !itemIDs.isEmpty {
            pendingScrollToStart = true
        }
        if state.scrollToStartToken != lastScrollToStartToken {
            lastScrollToStartToken = state.scrollToStartToken
            pendingScrollToStart = true
            pendingScrollRequest = nil
        }
        if let request = state.scrollRequest, request.token != lastScrollRequestToken {
            lastScrollRequestToken = request.token
            pendingScrollRequest = request
            pendingScrollToStart = false
        }
        flushPendingScroll(in: scrollView, isRTL: state.isRTL)
    }

    @discardableResult
    func flushPendingScroll(in scrollView: ShelfRailScrollView, isRTL: Bool) -> Bool {
        guard scrollView.contentView.bounds.width > 0 else { return false }
        var didScroll = false
        if pendingScrollToStart {
            pendingScrollToStart = false
            scrollToLeadingEdge(scrollView: scrollView, isRTL: isRTL)
            didScroll = true
        }
        if let request = pendingScrollRequest {
            guard indexByID[request.id] != nil else { return didScroll }
            pendingScrollRequest = nil
            scroll(to: request, scrollView: scrollView, isRTL: isRTL)
            didScroll = true
        }
        return didScroll
    }

    func handleViewportResized() {
        guard let scrollView else { return }
        if flushPendingScroll(in: scrollView, isRTL: lastRTL) { return }
        if lastRTL, !itemIDs.isEmpty {
            restoreRTLLeadingOffset(scrollTrigger.scrollOffsetX, scrollView: scrollView)
        } else {
            clampScrollOffsetIfNeeded(scrollView: scrollView, isRTL: lastRTL)
        }
    }

    func isPrefetchEligible(
        _ item: ClipboardItem,
        expectedByteSize: Int? = nil,
        expectedContentHash: String? = nil
    )
    -> Bool {
        guard let state = lastState,
              state.isHostVisible,
              !state.isHistoryLocked,
              !state.isHidden,
              !state.isPrivacyBlurred else { return false }
        let appState = shared.appState
        let screenSharingPrivacy = AppDefaults.store.value(for: Setting.screenSharingPrivacy)
        guard !appState.isHistoryLockedNow(),
              !appState.isContentCovered(screenSharingPrivacy: screenSharingPrivacy),
              !item.isDeleted,
              item.timedExpiry.map({ $0 > .now }) != false,
              item.type == .image || item.isSVGSource,
              item.sensitivityRaw == nil,
              !item.isNSFW,
              !item.isAlwaysCovered,
              !item.analysisPending,
              appState.collectionLock.admits(collectionID: item.collectionID, in: nil) else { return false }
        if let expectedByteSize, item.byteSize != expectedByteSize { return false }
        if let expectedContentHash, item.contentHash != expectedContentHash { return false }
        return true
    }

    func prefetchThumbnailIfEligible(_ item: ClipboardItem, targetPixel: Int) {
        let id = item.id
        guard prefetchTasks[id] == nil,
              isPrefetchEligible(item),
              ThumbnailCache.shared.entry(for: id, byteSize: item.byteSize) == nil else { return }
        let byteSize = item.byteSize
        let contentHash = item.contentHash
        let container = modelContainer
        let token = UUID()
        let task = Task(priority: .utility) { [weak self] in
            defer {
                if let self, self.prefetchTasks[id]?.token == token {
                    self.prefetchTasks.removeValue(forKey: id)
                }
            }
            guard !Task.isCancelled else { return }
            guard await MacScrollDecodeLimiter.shared.acquire() else { return }
            defer { Task { await MacScrollDecodeLimiter.shared.release() } }
            guard !Task.isCancelled,
                  let self,
                  let preItem = self.itemByID[id],
                  self.isPrefetchEligible(
                      preItem, expectedByteSize: byteSize, expectedContentHash: contentHash
                  ) else { return }
            let service = await ThumbnailServices.shared.service(for: container)
            guard !Task.isCancelled,
                  let result = await service.thumbnail(for: id, maxPixel: targetPixel),
                  let prepared = await PreparedImage.imageAndBackdrop(
                      from: result.data, animated: result.isAnimated, includeBackdrop: true
                  ),
                  !Task.isCancelled,
                  let liveItem = self.itemByID[id],
                  self.isPrefetchEligible(
                      liveItem, expectedByteSize: byteSize, expectedContentHash: contentHash
                  ) else { return }
            ThumbnailCache.shared.store(
                .init(
                    image: prepared.image,
                    isAnimated: result.isAnimated,
                    byteSize: byteSize,
                    backdrop: prepared.backdrop,
                    encodedCostBytes: result.data.count
                ),
                for: id
            )
        }
        prefetchTasks[id] = (token: token, task: task)
    }

    func cancelRemovedPrefetches() {
        for (id, entry) in prefetchTasks where itemByID[id] == nil {
            entry.task.cancel()
            prefetchTasks.removeValue(forKey: id)
        }
    }

    func cancelAllPrefetches() {
        for entry in prefetchTasks.values {
            entry.task.cancel()
        }
        prefetchTasks.removeAll()
    }

    func handleLiveScroll(started: Bool) {
        if started { ActivityGate.shared.noteActivity() }
        onLiveScrollChanged?(started)
        if isRecordingScroll {
            let transition = started ? "idle->interacting" : "interacting->idle"
            PerfSignposts.shelf.event("scrollPhase", "\(transition) \(ScrollReport.bodyTotals())")
        }
    }

    func handleBoundsChanged() {
        guard let scrollView, let collectionView else { return }
        let docWidth = currentDocumentWidth()
        let visibleRect = scrollView.contentView.bounds
        let offset = ShelfRailGeometry.leadingOffset(
            documentWidth: docWidth,
            visibleRect: visibleRect,
            isRTL: lastRTL
        )
        scrollTrigger.scrollOffsetX = offset
        scrollTrigger.scrolledPastStart = offset > 200
        if isRecordingScroll {
            PerfSignposts.shelf.event("scrollFrame", ScrollReport.bodyTotals())
            scrollReport.note(Double(visibleRect.origin.x))
        }
        if let maxIdx = collectionView.indexPathsForVisibleItems().map(\.item).max() {
            maybeTriggerPagination(visibleMaxIndex: maxIdx)
        }
    }

    func maybeTriggerPagination(visibleMaxIndex: Int) {
        guard let state = lastState, state.totalCount > items.count, !items.isEmpty else { return }
        guard visibleMaxIndex >= max(0, items.count - 12),
              lastPaginationTriggerCount != items.count else { return }
        lastPaginationTriggerCount = items.count
        paginationTask?.cancel()
        paginationTask = Task { @MainActor [weak self] in
            guard let self, !Task.isCancelled else { return }
            self.onNeedsMoreItems?()
        }
    }

    func currentDocumentWidth() -> CGFloat {
        let viewportWidth = scrollView?.contentView.bounds.width ?? 0
        let cardWidth = lastState?.cardSize.width ?? lastCardSize.width
        return ShelfRailGeometry.contentWidth(
            itemCount: itemIDs.count,
            cardWidth: cardWidth,
            viewportWidth: viewportWidth
        )
    }

    func scrollToLeadingEdge(scrollView: ShelfRailScrollView, isRTL: Bool) {
        let docWidth = currentDocumentWidth()
        let targetX = ShelfRailGeometry.startOriginX(
            documentWidth: docWidth,
            viewportWidth: scrollView.contentView.bounds.width,
            isRTL: isRTL
        )
        let clipView = scrollView.contentView
        clipView.setBoundsOrigin(NSPoint(x: targetX, y: clipView.bounds.origin.y))
        scrollView.reflectScrolledClipView(clipView)
        scrollTrigger.scrollOffsetX = 0
        scrollTrigger.scrolledPastStart = false
    }

    func restoreRTLLeadingOffset(_ leadingOffset: CGFloat, scrollView: ShelfRailScrollView) {
        let docWidth = currentDocumentWidth()
        let clipView = scrollView.contentView
        let targetX = ShelfRailGeometry.originX(
            forLeadingOffset: leadingOffset,
            documentWidth: docWidth,
            viewportWidth: clipView.bounds.width,
            isRTL: true
        )
        if abs(targetX - clipView.bounds.origin.x) > 0.5 {
            clipView.setBoundsOrigin(NSPoint(x: targetX, y: clipView.bounds.origin.y))
            scrollView.reflectScrolledClipView(clipView)
        }
        let updated = ShelfRailGeometry.leadingOffset(
            documentWidth: docWidth,
            visibleRect: clipView.bounds,
            isRTL: true
        )
        scrollTrigger.scrollOffsetX = updated
        scrollTrigger.scrolledPastStart = updated > 200
    }

    func clampScrollOffsetIfNeeded(scrollView: ShelfRailScrollView, isRTL: Bool) {
        let docWidth = currentDocumentWidth()
        let clipView = scrollView.contentView
        let maxX = max(0, docWidth - clipView.bounds.width)
        let currentX = clipView.bounds.origin.x
        let clamped = min(max(0, currentX), maxX)
        if abs(clamped - currentX) > 0.5 {
            clipView.setBoundsOrigin(NSPoint(x: clamped, y: clipView.bounds.origin.y))
            scrollView.reflectScrolledClipView(clipView)
        }
        let offset = ShelfRailGeometry.leadingOffset(
            documentWidth: docWidth,
            visibleRect: clipView.bounds,
            isRTL: isRTL
        )
        scrollTrigger.scrollOffsetX = offset
        scrollTrigger.scrolledPastStart = offset > 200
    }

    func scroll(
        to request: ShelfScrollRequest,
        scrollView: ShelfRailScrollView,
        isRTL: Bool
    ) {
        guard let index = indexByID[request.id], let state = lastState else { return }
        let docWidth = currentDocumentWidth()
        let clipView = scrollView.contentView
        let targetX = ShelfRailGeometry.centeredOriginX(
            forIndex: index,
            cardWidth: state.cardSize.width,
            viewportWidth: clipView.bounds.width,
            documentWidth: docWidth,
            isRTL: isRTL
        )
        let targetOrigin = NSPoint(x: targetX, y: clipView.bounds.origin.y)
        if request.animated, Motion.animation(.pestoMove) != nil {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.18
                ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                ctx.allowsImplicitAnimation = true
                clipView.animator().setBoundsOrigin(targetOrigin)
            } completionHandler: { [weak self, weak scrollView] in
                Task { @MainActor in
                    guard let self, let scrollView else { return }
                    scrollView.reflectScrolledClipView(scrollView.contentView)
                    self.handleBoundsChanged()
                }
            }
        } else {
            clipView.setBoundsOrigin(targetOrigin)
            scrollView.reflectScrolledClipView(clipView)
            handleBoundsChanged()
        }
    }
}
