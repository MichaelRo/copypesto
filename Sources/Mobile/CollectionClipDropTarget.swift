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
    @State private var isTargeted = false

    func body(content: Content) -> some View {
        if let collectionID {
            content
                .overlay {
                    if isTargeted {
                        RoundedRectangle(cornerRadius: 12).strokeBorder(accent, lineWidth: 2)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
                .onDrop(of: [ClipDrag.clipIDType], isTargeted: $isTargeted) { providers, location in
                    guard ClipDrag.isOwnDrag(providers) else { return false }
                    let x = direction == .rightToLeft ? width - location.x : location.x
                    let side = CollectionReorder.Side.at(x: x, width: width)
                    Task {
                        guard let source = await ClipDrag.clipID(in: providers),
                              library.collectionIDForReordering == collectionID else { return }
                        appState.reorderCollectionClip(source, relativeTo: itemID, side: side, in: library)
                    }
                    return true
                }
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
