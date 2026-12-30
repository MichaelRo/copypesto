// SPDX-License-Identifier: MIT
import Foundation
import PestoCore
import SwiftData

extension AppState {
    /// Clips dropped on the + button open the creator holding them; any drop ends the drag, or the shelf would keep
    /// treating a click outside as part of one.
    func takeDroppedClipForNewCollection() -> Bool {
        guard draggingPinboardID == nil else { return false }
        let dragged = draggingItemIDs
        defer {
            draggingItemIDs = []
            isDragging = false
        }
        guard !dragged.isEmpty, !isHistoryLockedNow() else { return false }
        var eligible: [UUID] = []
        if let container = historyContainer {
            let context = container.mainContext
            let fetched = (try? context.fetch(FetchDescriptor<ClipboardItem>(
                predicate: #Predicate { dragged.contains($0.id) }
            ))) ?? []
            let byID = Dictionary(fetched.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            for id in dragged {
                if let item = byID[id] {
                    guard collectionLock.admits(collectionID: item.collectionID, in: nil) else { continue }
                }
                eligible.append(id)
            }
        } else {
            eligible = dragged
        }
        guard !eligible.isEmpty else { return false }
        pendingNewCollectionClipIDs = eligible
        isCreatingCollection = true
        return true
    }

    /// Clips dropped on the Pinned chip pin and uncollect them in one Undo step so they appear under Pinned, while
    /// honoring history and collection locks and refusing snippet templates.
    @discardableResult
    func pinDroppedClip(in context: ModelContext) -> Bool {
        guard draggingPinboardID == nil else { return false }
        let dragged = draggingItemIDs
        defer {
            draggingItemIDs = []
            isDragging = false
        }
        guard !dragged.isEmpty, !isHistoryLockedNow() else { return false }
        let fetched = (try? context.fetch(FetchDescriptor<ClipboardItem>(
            predicate: #Predicate { dragged.contains($0.id) }
        ))) ?? []
        let byID = Dictionary(fetched.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let items = dragged.compactMap { byID[$0] }.filter { item in
            !item.isTemplate && collectionLock.admits(collectionID: item.collectionID, in: nil)
        }
        guard !items.isEmpty else { return false }
        let changing = items.filter { !$0.isPinned || $0.collectionID != nil }
        if !changing.isEmpty {
            clipEditor(context: context).edit(changing) {
                $0.isPinned = true
                $0.collectionID = nil
                $0.collectionOrder = nil
            }
        }
        return true
    }
}
