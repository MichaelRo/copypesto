// SPDX-License-Identifier: MIT
import UIKit

extension LibraryCollectionCoordinator {
    /// A layout swap (the phone's stack, the pad's split view) dismantles this grid and builds another, so where the
    /// person had scrolled to is handed to the library for the next grid's `restoreScrollAnchorIfNeeded`. Never while
    /// locked or covered: nothing of what was on screen outlives the lock.
    func captureScrollAnchor(in collectionView: UICollectionView) {
        // A grid that never laid out (a second swap straight after the first) holds nothing to hand on, and must not
        // wipe the anchor the first swap left.
        guard hasRestoredAnchor else { return }
        guard !config.appState.isHistoryLocked, !config.appState.secretReveal.isContentCovered else {
            config.library.scrollAnchor = nil
            return
        }
        let topOffset = -collectionView.adjustedContentInset.top
        let visibleTop = collectionView.contentOffset.y + collectionView.adjustedContentInset.top
        // The first card shown whole: one cut off by the bar is not where the person was reading.
        let firstWhole = collectionView.indexPathsForVisibleItems.sorted().first { indexPath in
            (collectionView.layoutAttributesForItem(at: indexPath)?.frame.minY ?? 0) >= visibleTop - 1
        }
        guard collectionView.contentOffset.y > topOffset + 8,
              let first = firstWhole ?? collectionView.indexPathsForVisibleItems.min(),
              let id = dataSource?.itemIdentifier(for: first) else
        {
            config.library.scrollAnchor = nil
            return
        }
        config.library.scrollAnchor = CardIdentity(id: id)
    }

    func restoreScrollAnchorIfNeeded(in collectionView: UICollectionView) {
        guard !hasRestoredAnchor else { return }
        hasRestoredAnchor = true
        guard let anchor = config.library.scrollAnchor, dataSource?.indexPath(for: anchor.id) != nil else { return }
        let targetScope = config.displayedScope
        Task { @MainActor [weak self, weak collectionView] in
            await Task.yield()
            guard let self, let collectionView,
                  self.config.displayedScope == targetScope,
                  self.config.library.scrollAnchor == anchor,
                  let indexPath = self.dataSource?.indexPath(for: anchor.id) else { return }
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
}
