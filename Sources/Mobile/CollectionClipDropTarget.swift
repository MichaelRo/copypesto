// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

struct CollectionClipDropTarget: ViewModifier {
    let collectionID: UUID?
    let itemID: UUID
    let width: CGFloat
    let listing: LibraryListing.Result
    @Environment(LibraryModel.self) private var library
    @Environment(MobileAppState.self) private var appState
    @Environment(\.layoutDirection) private var direction
    @Environment(\.pestoAccent) private var accent
    @State private var dropSide: CollectionReorder.Side?
    @State private var reorderCommitCount = 0

    func body(content: Content) -> some View {
        if let collectionID {
            content
                .overlay { insertionBarOverlay }
                .onDrop(of: [ClipDrag.clipIDType], delegate: CollectionClipDropDelegate(
                    isBlocked: { library.draggingClipID == itemID || library.draggingClipIDs.count > 1 },
                    sideAt: { location in
                        let x = direction == .rightToLeft ? width - location.x : location.x
                        return CollectionReorder.Side.at(x: x, width: width)
                    },
                    track: { dropSide = $0 },
                    reorder: { providers, side in
                        library.clearDrag()
                        guard ClipDrag.isOwnDrag(providers) else { return false }
                        Task {
                            let sources = await ClipDrag.clipIDs(in: providers)
                            guard sources.count == 1, let source = sources.first,
                                  source != itemID,
                                  library.collectionIDForReordering == collectionID else { return }
                            appState.reorderCollectionClip(source, relativeTo: itemID, side: side, in: library)
                            reorderCommitCount &+= 1
                        }
                        return true
                    }
                ))
                .sensoryFeedback(.selection, trigger: dropSide) { _, new in new != nil }
                .sensoryFeedback(.impact(weight: .light), trigger: reorderCommitCount)
                .accessibilityActions {
                    if !appState.secretReveal.isContentCovered, let index = listing.indexByID[itemID] {
                        if index > 0 {
                            Button("Move Earlier") {
                                move(relativeTo: listing.ids[index - 1], side: .before, collectionID: collectionID)
                                Announcer.announce(String(localized: "Moved earlier"))
                            }
                        }
                        if index + 1 < listing.ids.count {
                            Button("Move Later") {
                                move(relativeTo: listing.ids[index + 1], side: .after, collectionID: collectionID)
                                Announcer.announce(String(localized: "Moved later"))
                            }
                        }
                    }
                }
        } else {
            content
        }
    }

    private var insertionBarOverlay: some View {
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

    private func move(relativeTo neighbor: UUID, side: CollectionReorder.Side, collectionID: UUID) {
        guard library.collectionIDForReordering == collectionID else { return }
        appState.reorderCollectionClip(itemID, relativeTo: neighbor, side: side, in: library)
    }
}

private struct CollectionClipDropDelegate: DropDelegate {
    let isBlocked: () -> Bool
    let sideAt: (CGPoint) -> CollectionReorder.Side
    let track: (CollectionReorder.Side?) -> Void
    let reorder: ([NSItemProvider], CollectionReorder.Side) -> Bool

    func validateDrop(info: DropInfo) -> Bool {
        !isBlocked() && info.hasItemsConforming(to: [ClipDrag.clipIDType])
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        guard !isBlocked() else {
            track(nil)
            return DropProposal(operation: .cancel)
        }
        track(sideAt(info.location))
        return DropProposal(operation: .move)
    }

    func dropExited(info _: DropInfo) {
        track(nil)
    }

    func performDrop(info: DropInfo) -> Bool {
        defer { track(nil) }
        guard !isBlocked() else { return false }
        return reorder(info.itemProviders(for: [ClipDrag.clipIDType]), sideAt(info.location))
    }
}
