// SPDX-License-Identifier: MIT
import Foundation
import PestoCore
import SwiftData

extension MobileAppState {
    @discardableResult
    func reorderCollectionClip(
        _ source: UUID, relativeTo target: UUID, side: CollectionReorder.Side, in library: LibraryModel
    )
    -> Bool {
        guard !isHistoryLockedNow(),
              !secretReveal.isContentCovered,
              let collectionID = library.collectionIDForReordering,
              !LockedCollections.current().contains(collectionID),
              let context = historyContainer?.mainContext else { return false }

        var committed = false
        report("Couldn\u{2019}t reorder the collection.") {
            let board = try context.fetch(FetchDescriptor<Pinboard>(predicate: #Predicate { $0.id == collectionID }))
                .first
            guard let board, !board.isSmart else { return }
            let items = try context.fetch(FetchDescriptor<ClipboardItem>(
                predicate: #Predicate { $0.collectionID == collectionID }
            ))
            let updates = CollectionOrder.reorderUpdates(
                in: items, moving: source, relativeTo: target, side: side
            )
            guard !updates.isEmpty else { return }
            let changing = items.filter { updates[$0.id] != nil }
            guard !changing.isEmpty else { return }
            let mark = undoHistory?.recordedCount ?? 0
            clipEditor(context: context).edit(changing) { $0.collectionOrder = updates[$0.id] }
            offerUndo(since: mark)
            committed = true
        }
        return committed
    }
}
