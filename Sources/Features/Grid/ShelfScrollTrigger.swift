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
/// update only the rail without re-evaluating `GridView.body` (P1-3, P2-2).
/// Small histories (`<= 30` clips) render inline in a SwiftUI `ScrollView` so VoiceOver and UI automation reach every
/// clip immediately; larger histories (`> 30` clips, up to 5,000+) use the recycled `NSCollectionView` rail.
struct ShelfRailHostView: View {
    let trigger: ShelfScrollTrigger
    let usesPooledRail: Bool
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
    let listingVersion: UInt64
    let isFilterPending: Bool
    let syncValues: ShelfCardSharedContext.SyncValues
    let shared: ShelfCardSharedContext
    let modelContainer: ModelContainer
    let onLiveScrollChanged: (Bool) -> Void
    let onDiscreteScroll: () -> Void
    let onPointerMoved: (NSPoint) -> Void
    let onNeedsMoreItems: () -> Void
    let buildBackgroundMenu: () -> NSMenu?

    var body: some View {
        if usesPooledRail {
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
                    visualRevision: visualRevision,
                    listingVersion: listingVersion,
                    isFilterPending: isFilterPending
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
        } else {
            smallRail
        }
    }

    private var smallRail: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: CardMenuAnchor.cardSpacing) {
                    ForEach(Array(items.enumerated()), id: \.element.id) { idx, item in
                        FocusBoundCard(
                            focusState: shared.focusState,
                            index: idx,
                            itemID: item.id
                        ) { isFocused, revealsDetail in
                            if syncValues.isLight {
                                LightCard(item: item, isFocused: isFocused)
                            } else {
                                ShelfCardCellRoot.cardView(
                                    item: item,
                                    index: idx,
                                    isFocused: isFocused,
                                    revealsDetail: revealsDetail,
                                    isSelected: selection.contains(item.id),
                                    hasSelection: !selection.isEmpty,
                                    isFlashing: flashedID == item.id,
                                    isSuggested: suggestedID == item.id,
                                    revealedFromOutside: revealedCoverIDs.contains(item.id),
                                    secretRevealedFromOutside: revealedSecretIDs.contains(item.id),
                                    drawnHash: ShelfCardCellModel.cellDrawnHash(of: item),
                                    rowContext: syncValues.rowContext,
                                    appState: syncValues.appState,
                                    focusAnchor: shared.focusAnchor,
                                    scrollState: shared.scrollState,
                                    cardInsertion: shared.cardInsertion,
                                    showRequest: syncValues.showRequest,
                                    unavailableHotkeySlots: syncValues.unavailableHotkeySlots,
                                    previewsAllowed: syncValues.previewsAllowed,
                                    hideSecretsGeneration: syncValues.hideSecretsGeneration,
                                    canRevealHidden: syncValues.canRevealHidden,
                                    inCollection: syncValues.inCollection,
                                    displayedCount: syncValues.displayedCount,
                                    cardDimensions: cardSize,
                                    onReorderItem: syncValues.onReorderItem,
                                    onReorderAccessibilityMove: syncValues.onReorderAccessibilityMove
                                )
                            }
                        }
                        .id(item.id)
                    }
                }
                .padding(.horizontal, CardMenuAnchor.leadingMargin)
                .padding(.vertical, ShelfHeight.liftRoom / 2)
            }
            .defaultScrollAnchor(.leading)
            .onScrollGeometryChange(for: CGFloat.self) { geo in
                isRTL
                    ? max(0, geo.contentSize.width + geo.contentInsets.leading - geo.visibleRect.maxX)
                    : max(0, geo.visibleRect.minX + geo.contentInsets.leading)
            } action: { _, offset in
                trigger.scrollOffsetX = offset
                trigger.scrolledPastStart = offset > 4
            }
            .onScrollPhaseChange { _, phase in
                onLiveScrollChanged(phase != .idle)
            }
            .onContinuousHover { phase in
                if case .active = phase {
                    onPointerMoved(NSEvent.mouseLocation)
                }
            }
            .onChange(of: trigger.scrollToStartToken) { _, _ in
                if let firstID = trigger.leadingItemID ?? items.first?.id {
                    proxy.scrollTo(firstID, anchor: .leading)
                }
            }
            .onChange(of: trigger.request?.token) { _, _ in
                guard let req = trigger.request else { return }
                if req.animated {
                    withAnimation(Motion.animation(.pestoQuick)) { proxy.scrollTo(req.id, anchor: .center) }
                } else {
                    proxy.scrollTo(req.id, anchor: .center)
                }
            }
            .environment(\.cardActions, syncValues.cardActions)
            .environment(\.clipEditor, syncValues.clipEditor)
            .environment(\.cardDragCoordinator, shared.dragCoordinator)
            .opacity(isHidden ? 0 : 1)
            .allowsHitTesting(!isHidden)
            .accessibilityHidden(isHidden)
            .accessibilityLabel(String(localized: "Clips"))
            .accessibilityValue(CountText.clips(totalCount))
        }
    }
}
