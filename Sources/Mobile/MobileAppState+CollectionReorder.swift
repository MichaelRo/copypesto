// SPDX-License-Identifier: MIT
import Foundation
import PestoCore
import SwiftData

extension MobileAppState {
    func reorderCollectionClip(
        _ source: UUID, relativeTo target: UUID, side: CollectionReorder.Side, in library: LibraryModel
    ) {
        guard !isHistoryLockedNow(), let collectionID = library.collectionIDForReordering,
              !LockedCollections.current().contains(collectionID),
              let context = historyContainer?.mainContext else { return }

        report("Couldn\u{2019}t reorder the collection.") {
            let board = try context.fetch(FetchDescriptor<Pinboard>(predicate: #Predicate { $0.id == collectionID }))
                .first
            guard let board, !board.isSmart else { return }
            let items = try context.fetch(FetchDescriptor<ClipboardItem>(
                predicate: #Predicate { $0.collectionID == collectionID }
            ))
            let current = CollectionOrder.sorted(items).map(\.id)
            let reordered = CollectionReorder.order(current, moving: source, relativeTo: target, side: side)
            guard current != reordered else { return }

            let positions = Dictionary(uniqueKeysWithValues: reordered.enumerated().map { ($1, $0) })
            let mark = undoHistory?.recordedCount ?? 0
            clipEditor(context: context).edit(items) { $0.collectionOrder = positions[$0.id] }
            offerUndo(since: mark)
        }
    }
}
