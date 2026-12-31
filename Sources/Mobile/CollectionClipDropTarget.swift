// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// Grid-level reorder hover & commit state shared with leaf insertion-bar overlays and one haptic feedback bridge so
/// cards never attach per-card `.onDrop` delegates or `.sensoryFeedback` modifiers (P0-2).
@MainActor
@Observable
final class ReorderDropState {
    var targetItemID: UUID?
    var targetSide: CollectionReorder.Side?
    var hoverStepCount = 0
    var commitCount = 0

    func update(itemID: UUID?, side: CollectionReorder.Side?) {
        let changed = targetItemID != itemID || targetSide != side
        guard changed else { return }
        targetItemID = itemID
        targetSide = side
        if itemID != nil, side != nil {
            hoverStepCount &+= 1
        }
    }

    func clear() {
        guard targetItemID != nil || targetSide != nil else { return }
        targetItemID = nil
        targetSide = nil
    }

    /// Single grid-level haptic bridge for reorder hover and drop commit (replaces 2× `.sensoryFeedback` per card).
    struct FeedbackBridge: View {
        let state: ReorderDropState

        var body: some View {
            Color.clear
                .sensoryFeedback(.selection, trigger: state.hoverStepCount)
                .sensoryFeedback(.impact(weight: .light), trigger: state.commitCount)
        }
    }
}

/// Pure hit-tester mapping a drag location inside the `LazyVGrid` coordinate space to its target clip and insertion
/// side in `O(1)` time, accounting for both LTR and RTL grid column flow.
enum CollectionGridDropResolver {
    struct Target: Equatable {
        let itemID: UUID
        let side: CollectionReorder.Side
    }

    struct GridMetrics {
        let columns: Int
        let cardWidth: CGFloat
        let cardHeight: CGFloat
        let layoutDirection: LayoutDirection
    }

    static func target(
        at location: CGPoint,
        ids: [UUID],
        metrics: GridMetrics
    )
    -> Target? {
        guard !ids.isEmpty, metrics.columns >= 1, metrics.cardWidth > 0, metrics.cardHeight > 0,
              location.x.isFinite, location.y.isFinite else { return nil }
        let totalWidth = CGFloat(metrics.columns) * metrics.cardWidth
            + CGFloat(max(0, metrics.columns - 1)) * CardGridLayout.spacing
        let logicalX = metrics.layoutDirection == .rightToLeft ? totalWidth - location.x : location.x
        let logicalPoint = CGPoint(x: logicalX, y: location.y)
        guard let index = CardGridLayout.cardIndex(
            at: logicalPoint,
            itemCount: ids.count,
            columns: metrics.columns,
            cardWidth: metrics.cardWidth,
            cardHeight: metrics.cardHeight,
            allowsGutter: true
        ), ids.indices.contains(index) else { return nil }
        let column = index % metrics.columns
        let stepX = metrics.cardWidth + CardGridLayout.spacing
        let xInCell = min(max(logicalX - CGFloat(column) * stepX, 0), metrics.cardWidth)
        let side = CollectionReorder.Side.at(x: xInCell, width: metrics.cardWidth)
        return Target(itemID: ids[index], side: side)
    }
}

/// Lightweight leaf overlay showing the insertion bar only on the currently hovered card while reordering.
struct CardInsertionBarOverlay: View {
    let state: ReorderDropState
    let itemID: UUID
    @Environment(LibraryModel.self) private var library
    @Environment(\.pestoAccent) private var accent

    var body: some View {
        let dropSide: CollectionReorder.Side? = state.targetItemID == itemID ? state.targetSide : nil
        ZStack {
            if let dropSide, library.draggingClipID != itemID, library.draggingClipIDs.count <= 1 {
                HStack(spacing: 0) {
                    if dropSide == .after { Spacer(minLength: 0) }
                    Capsule()
                        .fill(accent)
                        .frame(width: DragVisualTokens.insertionBarWidth)
                        .padding(.vertical, DragVisualTokens.cardInsertionVerticalInset)
                        .shadow(color: accent.opacity(0.45), radius: DragVisualTokens.insertionGlowRadius)
                        .offset(x: dropSide == .before ? -5 : 5)
                    if dropSide == .before { Spacer(minLength: 0) }
                }
                .transition(.opacity)
            }
        }
        .animation(Motion.animation(.pestoQuick), value: dropSide)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// One grid-level drop target for reordering clips inside a manual collection (P0-2).
struct CollectionGridDropModifier: ViewModifier {
    let collectionID: UUID?
    let visibleIDs: [UUID]
    let columns: Int
    let cardWidth: CGFloat
    let cardHeight: CGFloat
    let state: ReorderDropState
    @Environment(LibraryModel.self) private var library
    @Environment(MobileAppState.self) private var appState
    @Environment(\.layoutDirection) private var direction

    func body(content: Content) -> some View {
        if let collectionID {
            content.onDrop(of: [ClipDrag.clipIDType], delegate: Delegate(
                resolveTarget: { location in
                    guard !appState.isHistoryLockedNow(),
                          !appState.secretReveal.isContentCovered,
                          !LockedCollections.current().contains(collectionID),
                          library.draggingClipIDs.count <= 1 else { return nil }
                    guard let resolved = CollectionGridDropResolver.target(
                        at: location,
                        ids: visibleIDs,
                        metrics: .init(
                            columns: columns,
                            cardWidth: cardWidth,
                            cardHeight: cardHeight,
                            layoutDirection: direction
                        )
                    ), resolved.itemID != library.draggingClipID else { return nil }
                    return resolved
                },
                track: { target in
                    state.update(itemID: target?.itemID, side: target?.side)
                },
                reorder: { providers, target in
                    library.clearDrag()
                    guard !appState.isHistoryLockedNow(),
                          !appState.secretReveal.isContentCovered,
                          !LockedCollections.current().contains(collectionID),
                          ClipDrag.isOwnDrag(providers) else { return false }
                    Task {
                        let sources = await ClipDrag.clipIDs(in: providers)
                        guard sources.count == 1, let source = sources.first,
                              source != target.itemID,
                              library.collectionIDForReordering == collectionID else { return }
                        if appState.reorderCollectionClip(
                            source,
                            relativeTo: target.itemID,
                            side: target.side,
                            in: library
                        ) {
                            state.commitCount &+= 1
                        }
                    }
                    return true
                }
            ))
        } else {
            content
        }
    }

    private struct Delegate: DropDelegate {
        let resolveTarget: (CGPoint) -> CollectionGridDropResolver.Target?
        let track: (CollectionGridDropResolver.Target?) -> Void
        let reorder: ([NSItemProvider], CollectionGridDropResolver.Target) -> Bool

        func validateDrop(info: DropInfo) -> Bool {
            info.hasItemsConforming(to: [ClipDrag.clipIDType])
        }

        func dropUpdated(info: DropInfo) -> DropProposal? {
            guard let target = resolveTarget(info.location) else {
                track(nil)
                return DropProposal(operation: .cancel)
            }
            track(target)
            return DropProposal(operation: .move)
        }

        func dropExited(info _: DropInfo) {
            track(nil)
        }

        func performDrop(info: DropInfo) -> Bool {
            defer { track(nil) }
            guard let target = resolveTarget(info.location) else { return false }
            return reorder(info.itemProviders(for: [ClipDrag.clipIDType]), target)
        }
    }
}
