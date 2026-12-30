// SPDX-License-Identifier: MIT
import PestoCore
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

extension CommandBarView {
    /// The row's drop target (reordering past the last chip, the gaps) sits on a background layer of the row's
    /// frame: an `.onDrop` on the row itself gave its whole frame to the first chip's accessibility element, which
    /// then covered the inline collection field and the chips after it whenever no app chip followed them.
    var chipRowDropLayer: some View {
        Color.clear
            .contentShape(Rectangle())
            .onDrop(
                of: [UTType(exportedAs: DragTypes.collectionIDType), UTType.text, UTType.data],
                delegate: ChipRowDropDelegate(
                    appState: appState,
                    baseOrder: pinboards.map(\.id),
                    isRTL: layoutDirection == .rightToLeft,
                    geometry: chipGeometry,
                    insertion: chipInsertion,
                    onCommit: { persistPinboardOrder($0, moved: appState.draggingPinboardID) }
                )
            )
            .accessibilityHidden(true)
    }

    func reorderPinboard(_ sourceID: UUID, relativeTo targetID: UUID, side: CollectionReorder.Side) {
        let order = CollectionReorder.order(pinboards.map(\.id), moving: sourceID, relativeTo: targetID, side: side)
        withAnimation(Motion.animation(.pestoMove)) {
            persistPinboardOrder(order, moved: sourceID)
        }
    }
}

extension CommandBarView {
    /// Saves a new collection from the inline creator. When a card's New Collection… or a drop on the + button named
    /// clips, they go into it as part of the same Undo step.
    func addCollection(_ new: Pinboard) {
        guard !appState.isHistoryLockedNow() else { return }
        let clipIDs = appState.pendingNewCollectionClipIDs
        appState.attempt("Couldn\u{2019}t add the collection") {
            let store = appState.collectionStore(context: modelContext)
            if clipIDs.isEmpty {
                try store.insert(.create, [new])
            } else {
                let fetched = try modelContext.fetch(FetchDescriptor<ClipboardItem>(
                    predicate: #Predicate { clipIDs.contains($0.id) }
                ))
                let items = fetched.filter {
                    appState.collectionLock.admits(collectionID: $0.collectionID, in: appState.selectedCollectionID)
                }
                if items.isEmpty {
                    try store.insert(.create, [new])
                } else {
                    try store.create(new, moving: items)
                    appState.clipEditor(context: modelContext).refresh(items)
                }
            }
        }
    }

    /// A clip dropped on the + button opens the creator; its name confirms, and the clip goes into the collection.
    func dropOnNewCollection() -> Bool {
        withAnimation(Motion.animation()) { appState.takeDroppedClipForNewCollection() }
    }
}
