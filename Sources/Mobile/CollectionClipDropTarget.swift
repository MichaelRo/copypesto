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

    func body(content: Content) -> some View {
        if let collectionID {
            content
                .overlay {
                    if let dropSide {
                        HStack(spacing: 0) {
                            if dropSide == .after { Spacer(minLength: 0) }
                            Capsule()
                                .fill(accent)
                                .frame(width: 3.5)
                                .padding(.vertical, 6)
                                .shadow(color: accent.opacity(0.45), radius: 3)
                                .offset(x: dropSide == .before ? -5 : 5)
                            if dropSide == .before { Spacer(minLength: 0) }
                        }
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                    }
                }
                .onDrop(of: [ClipDrag.clipIDType], delegate: CollectionClipDropDelegate(
                    sideAt: { location in
                        let x = direction == .rightToLeft ? width - location.x : location.x
                        return CollectionReorder.Side.at(x: x, width: width)
                    },
                    track: { dropSide = $0 },
                    reorder: { providers, side in
                        guard ClipDrag.isOwnDrag(providers) else { return false }
                        Task {
                            guard let source = await ClipDrag.clipID(in: providers),
                                  library.collectionIDForReordering == collectionID else { return }
                            appState.reorderCollectionClip(source, relativeTo: itemID, side: side, in: library)
                        }
                        return true
                    }
                ))
                .accessibilityActions {
                    if let index = listing.indexByID[itemID] {
                        if index > 0 {
                            Button("Move Earlier") {
                                move(relativeTo: listing.ids[index - 1], side: .before, collectionID: collectionID)
                            }
                        }
                        if index + 1 < listing.ids.count {
                            Button("Move Later") {
                                move(relativeTo: listing.ids[index + 1], side: .after, collectionID: collectionID)
                            }
                        }
                    }
                }
        } else {
            content
        }
    }

    private func move(relativeTo neighbor: UUID, side: CollectionReorder.Side, collectionID: UUID) {
        guard library.collectionIDForReordering == collectionID else { return }
        appState.reorderCollectionClip(itemID, relativeTo: neighbor, side: side, in: library)
    }
}

private struct CollectionClipDropDelegate: DropDelegate {
    let sideAt: (CGPoint) -> CollectionReorder.Side
    let track: (CollectionReorder.Side?) -> Void
    let reorder: ([NSItemProvider], CollectionReorder.Side) -> Bool

    func validateDrop(info: DropInfo) -> Bool {
        info.hasItemsConforming(to: [ClipDrag.clipIDType])
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        track(sideAt(info.location))
        return DropProposal(operation: .move)
    }

    func dropExited(info _: DropInfo) {
        track(nil)
    }

    func performDrop(info: DropInfo) -> Bool {
        defer { track(nil) }
        return reorder(info.itemProviders(for: [ClipDrag.clipIDType]), sideAt(info.location))
    }
}
