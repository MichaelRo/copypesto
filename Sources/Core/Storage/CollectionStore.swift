// SPDX-License-Identifier: MIT
import Foundation
import SwiftData

/// Changes to collections on a context, each remembered for Undo as one action (ADR 0008). The analogue of
/// `ClipEditor` for the chip bar and Settings → Collections: save through `saveOrRollback`, then record what moved.
/// Every change throws `HistoryLockedError` while the history is locked; the lock has no default, so no caller can
/// leave it out.
@MainActor
public struct CollectionStore {
    private let context: ModelContext
    private let undoHistory: UndoHistory?
    private let isLocked: @MainActor () -> Bool

    public init(context: ModelContext, undoHistory: UndoHistory?, isLocked: @escaping @MainActor () -> Bool) {
        self.context = context
        self.undoHistory = undoHistory
        self.isLocked = isLocked
    }

    private func requireUnlocked() throws {
        if isLocked() { throw HistoryLockedError() }
    }

    /// Applies `change` to collections already in the context and saves. Only collections that differ afterwards are
    /// remembered.
    public func edit(_ kind: CollectionChangeKind, _ boards: [Pinboard], _ change: () -> Void) throws {
        try requireUnlocked()
        let before = Dictionary(boards.map { ($0.id, PinboardSnapshot($0)) }, uniquingKeysWith: { first, _ in first })
        change()
        try context.saveOrRollback()
        record(kind, boards.compactMap { board in
            let now = PinboardSnapshot(board)
            guard let was = before[board.id], was != now else { return nil }
            return CollectionChange(id: board.id, before: was, after: now)
        })
    }

    /// Inserts new collections and saves. When `clearingTombstones` is true, any deletion tombstones matching the
    /// inserted collection IDs are removed in the same save (e.g. re-adding a built-in suggestion like Snippets).
    public func insert(_ kind: CollectionChangeKind, _ boards: [Pinboard], clearingTombstones: Bool = false) throws {
        try requireUnlocked()
        if clearingTombstones {
            for board in boards {
                let id = board.id
                try context.fetch(FetchDescriptor<DeletedItemTombstone>(
                    predicate: #Predicate { $0.id == id }
                )).forEach(context.delete)
            }
        }
        boards.forEach { context.insert($0) }
        try context.saveOrRollback()
        record(kind, boards.map { CollectionChange(id: $0.id, before: nil, after: PinboardSnapshot($0)) })
    }

    /// Creates a collection and moves clips into it, remembered as one action: one Undo takes the clips back out and
    /// removes the collection. A smart collection takes no clips (`CollectionTargets`).
    public func create(_ board: Pinboard, moving items: [ClipboardItem]) throws {
        try requireUnlocked()
        let moving = CollectionTargets.accepts(board) ? items : []
        let before = moving.map { ClipFieldState($0) }
        context.insert(board)
        for item in moving {
            item.collectionID = board.id
            item.collectionOrder = nil
        }
        try context.saveOrRollback()
        guard let undoHistory else { return }
        let created = UndoEntry(.collectionsChanged(
            .create, [CollectionChange(id: board.id, before: nil, after: PinboardSnapshot(board))]
        ))
        let edits = zip(moving, before).compactMap { ClipEdit(id: $0.id, before: $1, after: ClipFieldState($0)) }
        undoHistory.record(edits.isEmpty ? created : UndoEntry(.group([created, UndoEntry(.clipsEdited(edits))])))
    }

    private func record(_ kind: CollectionChangeKind, _ changes: [CollectionChange]) {
        guard let undoHistory, !changes.isEmpty else { return }
        undoHistory.record(UndoEntry(.collectionsChanged(kind, changes)))
    }
}
