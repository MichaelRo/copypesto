// SPDX-License-Identifier: MIT
import PestoCore
import SwiftData
import SwiftUI
import Synchronization

/// Holds programmatic scroll requests outside `GridView`'s `@State`, so neither setting a target nor live scroll
/// geometry updates ever invalidate `GridView.body`.
@MainActor
@Observable
final class ShelfScrollTrigger {
    var request: ShelfScrollRequest?
    var scrollToStartToken = 0
    var leadingItemID: UUID?
    /// Stored outside `@State` and `@Observable` so live scroll geometry updates never invalidate SwiftUI views.
    @ObservationIgnored var scrolledPastStart = false
    @ObservationIgnored private let liveOffsetX = Mutex<CGFloat>(0)

    nonisolated var scrollOffsetX: CGFloat {
        get { liveOffsetX.withLock { $0 } }
        set { liveOffsetX.withLock { $0 = newValue } }
    }

    func scrollToStart(firstItemID: UUID? = nil) {
        request = nil
        leadingItemID = firstItemID
        scrollToStartToken &+= 1
    }
}

/// Keeps collection-switch slide/fade state out of `GridView.body` so switching collections does not rebuild the
/// entire grid three times per animation.
@MainActor
@Observable
final class ShelfCollectionTransition {
    var shift: CGFloat = 0
    var opacity: Double = 1
}

struct ShelfCollectionTransitionView<Content: View>: View {
    let transition: ShelfCollectionTransition
    @ViewBuilder let content: () -> Content

    var body: some View {
        content()
            .offset(x: transition.shift)
            .opacity(transition.opacity)
    }
}

/// Isolates `@Observable ShelfScrollTrigger` reads from `GridView.body` so programmatic focus scrolls (arrow keys)
/// update only `ShelfCollectionView` without re-evaluating `GridView.body` (P1-3, P2-2).
struct ShelfRailHostView: View {
    let trigger: ShelfScrollTrigger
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
    let visualRevision: Int
    let syncValues: ShelfCardSharedContext.SyncValues
    let shared: ShelfCardSharedContext
    let modelContainer: ModelContainer
    let onLiveScrollChanged: (Bool) -> Void
    let onDiscreteScroll: () -> Void
    let onPointerMoved: (NSPoint) -> Void
    let onNeedsMoreItems: () -> Void
    let buildBackgroundMenu: () -> NSMenu?

    var body: some View {
        ShelfCollectionView(
            state: ShelfCollectionView.SnapshotState(
                items: items,
                totalCount: totalCount,
                isHidden: isHidden,
                isHostVisible: isHostVisible,
                isHistoryLocked: isHistoryLocked,
                isPrivacyBlurred: isPrivacyBlurred,
                cardSize: cardSize,
                isRTL: isRTL,
                selection: selection,
                flashedID: flashedID,
                suggestedID: suggestedID,
                revealedCoverIDs: revealedCoverIDs,
                revealedSecretIDs: revealedSecretIDs,
                shouldAnimateDiff: shouldAnimateDiff,
                scrollToStartToken: trigger.scrollToStartToken,
                scrollRequest: trigger.request,
                visualRevision: visualRevision
            ),
            syncValues: syncValues,
            shared: shared,
            scrollTrigger: trigger,
            modelContainer: modelContainer,
            onLiveScrollChanged: onLiveScrollChanged,
            onDiscreteScroll: onDiscreteScroll,
            onPointerMoved: onPointerMoved,
            onNeedsMoreItems: onNeedsMoreItems,
            buildBackgroundMenu: buildBackgroundMenu
        )
    }
}
