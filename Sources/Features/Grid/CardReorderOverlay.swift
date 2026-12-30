// SPDX-License-Identifier: MIT
import AppKit
import Observation
import PestoCore
import SwiftUI
import UniformTypeIdentifiers

/// Isolated observable model for the card-reorder insertion bar so pointer movement across cards during a drag never
/// invalidates `GridView.body` or rebuilds `CardActions`.
@MainActor
@Observable
final class CardInsertionModel {
    private(set) var bar: CollectionReorder.InsertionBar?

    func update(_ next: CollectionReorder.InsertionBar?) {
        guard bar != next else { return }
        bar = next
        if next != nil {
            NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
        }
    }

    func clearIfTargeting(_ id: UUID) {
        if bar?.target == id { bar = nil }
    }

    func clear() {
        bar = nil
    }
}

/// Dims only the single card currently being dragged, keeping `GridView.body` free of per-card drag subscriptions.
struct CardDragSourceDimmer: ViewModifier {
    let itemID: UUID
    @Environment(AppState.self) private var appState

    private var isDraggingThisCard: Bool {
        appState.draggingItemID == itemID
    }

    func body(content: Content) -> some View {
        content
            .opacity(isDraggingThisCard ? DragVisualTokens.sourceDimmedOpacity : 1)
            .animation(Motion.animation(.pestoQuick), value: isDraggingThisCard)
    }
}

/// Renders the unified accent `Capsule` insertion bar for a single card in a manual collection, mirroring in RTL.
struct CardInsertionBarOverlay: View {
    let itemID: UUID
    let model: CardInsertionModel
    @Environment(\.pestoAccent) private var accent
    @Environment(\.layoutDirection) private var direction

    private var side: CollectionReorder.Side? {
        guard let bar = model.bar, bar.target == itemID else { return nil }
        return bar.side
    }

    var body: some View {
        let currentSide = side
        let sign: CGFloat = direction == .rightToLeft ? -1 : 1
        ZStack {
            if let currentSide {
                HStack(spacing: 0) {
                    if currentSide == .after { Spacer(minLength: 0) }
                    Capsule()
                        .fill(accent)
                        .frame(width: DragVisualTokens.insertionBarWidth)
                        .padding(.vertical, DragVisualTokens.cardInsertionVerticalInset)
                        .offset(x: (currentSide == .before ? -5 : 5) * sign)
                    if currentSide == .before { Spacer(minLength: 0) }
                }
                .transition(.opacity)
            }
        }
        .animation(Motion.animation(.pestoQuick), value: currentSide)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// Conditional reorder drop target overlay on a card in a manual collection, honoring RTL geometry and isolated state.
struct ConditionalCardDropModifier: ViewModifier {
    let isActive: Bool
    let appState: AppState
    let targetID: UUID
    let cardWidth: CGFloat
    let canReorder: Bool
    let insertion: CardInsertionModel
    let onReorder: (UUID, CollectionReorder.Side) -> Void
    @Environment(\.layoutDirection) private var direction

    private static let dropTypes: [String] = [
        DragTypes.clipIDType,
        UTType.utf8PlainText.identifier, UTType.plainText.identifier,
        UTType.png.identifier, UTType.tiff.identifier, UTType.fileURL.identifier,
        UTType.data.identifier
    ]

    func body(content: Content) -> some View {
        content.overlay {
            if isActive {
                Color.clear
                    .contentShape(.rect)
                    .onDrop(
                        of: Self.dropTypes,
                        delegate: Delegate(
                            appState: appState,
                            targetID: targetID,
                            cardWidth: cardWidth,
                            isRTL: direction == .rightToLeft,
                            canReorder: canReorder,
                            insertion: insertion,
                            onReorder: onReorder
                        )
                    )
            }
        }
    }

    private struct Delegate: DropDelegate {
        let appState: AppState
        let targetID: UUID
        let cardWidth: CGFloat
        let isRTL: Bool
        let canReorder: Bool
        let insertion: CardInsertionModel
        let onReorder: (UUID, CollectionReorder.Side) -> Void

        private func side(for location: CGPoint) -> CollectionReorder.Side {
            let width = max(cardWidth, 1)
            let logicalX = isRTL ? width - location.x : location.x
            return CollectionReorder.Side.at(x: logicalX, width: width)
        }

        func validateDrop(info _: DropInfo) -> Bool {
            canReorder && appState.draggingItemID != nil && appState.draggingItemID != targetID
        }

        func dropUpdated(info: DropInfo) -> DropProposal? {
            guard canReorder, let sourceID = appState.draggingItemID, sourceID != targetID else { return nil }
            insertion.update(CollectionReorder.InsertionBar(target: targetID, side: side(for: info.location)))
            return DropProposal(operation: .move)
        }

        func dropExited(info _: DropInfo) {
            insertion.clearIfTargeting(targetID)
        }

        func performDrop(info: DropInfo) -> Bool {
            defer {
                insertion.clear()
                appState.draggingItemID = nil
                appState.isDragging = false
            }
            guard canReorder, let sourceID = appState.draggingItemID, sourceID != targetID else { return false }
            onReorder(sourceID, side(for: info.location))
            return true
        }
    }
}
