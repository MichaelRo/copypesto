// SPDX-License-Identifier: MIT
import PestoCore
import SwiftData
import UIKit

extension MobileAppState {
    func fileDraggedClip(from providers: [NSItemProvider], into collectionID: UUID) -> Bool {
        guard !isHistoryLockedNow() else { return false }
        return ClipDrag.loadClipID(from: providers) { [weak self] sourceID in
            if let sourceID { self?.fileDraggedClip(sourceID, into: collectionID) }
        }
    }

    private func fileDraggedClip(_ sourceID: UUID, into collectionID: UUID) {
        guard !isHistoryLockedNow(), let context = historyContainer?.mainContext else { return }
        report("Couldn\u{2019}t move the clip.") {
            let board = try context.fetch(FetchDescriptor<Pinboard>(predicate: #Predicate { $0.id == collectionID }))
                .first
            guard let board, !board.isSmart else { return }
            guard let item = try context.fetch(FetchDescriptor<ClipboardItem>(predicate: #Predicate {
                $0.id == sourceID
            })).first, item.collectionID != collectionID, secretReveal.concealment(for: item).allowsDrag else { return }

            let lock = secretReveal.collectionLock(locked: AppDefaults.store.value(for: Setting.lockedCollections))
            guard lock.admits(collectionID: item.collectionID, in: item.collectionID) else { return }
            let mark = undoHistory?.recordedCount ?? 0
            moveToCollection(item, collectionID: collectionID)
            offerUndo(since: mark)
        }
    }
}
