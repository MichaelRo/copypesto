// SPDX-License-Identifier: MIT
import PestoCore
import SwiftData
import SwiftUI
import UIKit

extension MobileAppState {
    func unfileDraggedClip(from providers: [NSItemProvider]) -> Bool {
        guard !isHistoryLockedNow() else { return false }
        return ClipDrag.loadClipIDs(from: providers) { [weak self] sourceIDs in
            if !sourceIDs.isEmpty { self?.unfileDraggedClips(sourceIDs) }
        }
    }

    func fileDraggedClip(from providers: [NSItemProvider], into collectionID: UUID) -> Bool {
        guard !isHistoryLockedNow() else { return false }
        return ClipDrag.loadClipIDs(from: providers) { [weak self] sourceIDs in
            if !sourceIDs.isEmpty { self?.fileDraggedClips(sourceIDs, into: collectionID) }
        }
    }

    /// Clips dropped on the + chip: the collection editor opens, and eligible clips go into what it creates.
    func beginCollection(fromDraggedClip providers: [NSItemProvider], in library: LibraryModel) -> Bool {
        guard !isHistoryLockedNow() else { return false }
        return ClipDrag.loadClipIDs(from: providers) { [weak self] sourceIDs in
            guard let self, !sourceIDs.isEmpty, !isHistoryLockedNow() else { return }
            let lock = secretReveal.collectionLock(locked: AppDefaults.store.value(for: Setting.lockedCollections))
            let eligible = sourceIDs.filter { id in
                guard let item = historyStore?.item(for: id),
                      !item.isDeleted,
                      secretReveal.concealment(for: item).allowsDrag else { return false }
                return lock.admits(collectionID: item.collectionID, in: nil)
            }
            guard !eligible.isEmpty else { return }
            library.beginNewCollection(with: eligible)
        }
    }

    func pinDraggedClip(from providers: [NSItemProvider]) -> Bool {
        guard !isHistoryLockedNow() else { return false }
        return ClipDrag.loadClipIDs(from: providers) { [weak self] sourceIDs in
            guard let self, !sourceIDs.isEmpty else { return }
            Task { await self.pinDraggedClips(sourceIDs) }
        }
    }

    func reorderDraggedCollection(
        from providers: [NSItemProvider], relativeTo targetID: UUID, side: CollectionReorder.Side
    )
    -> Bool {
        guard !isHistoryLockedNow() else { return false }
        return ClipDrag.loadCollectionID(from: providers) { [weak self] sourceID in
            guard let self, let sourceID else { return }
            self.reorderCollection(sourceID, relativeTo: targetID, side: side)
        }
    }

    func reorderCollection(_ sourceID: UUID, relativeTo targetID: UUID, side: CollectionReorder.Side) {
        guard !isHistoryLockedNow(), sourceID != targetID, let context = historyContainer?.mainContext else { return }
        report("Couldn\u{2019}t reorder collections.") {
            let collections = try context.fetch(FetchDescriptor<Pinboard>(sortBy: [SortDescriptor(\.sortOrder)]))
            let current = collections.map(\.id)
            let order = CollectionReorder.order(current, moving: sourceID, relativeTo: targetID, side: side)
            guard order != current else { return }
            let byID = Dictionary(collections.map { ($0.id, $0) }) { first, _ in first }
            let mark = undoHistory?.recordedCount ?? 0
            try withAnimation(Motion.animation(.pestoMove)) {
                try collectionStore(context: context).edit(.reorder, collections) {
                    for (offset, id) in order.enumerated() {
                        byID[id]?.sortOrder = offset
                    }
                }
            }
            offerUndo(since: mark)
        }
    }

    func pinDraggedClip(_ sourceID: UUID) async {
        await pinDraggedClips([sourceID])
    }

    func pinDraggedClips(_ sourceIDs: [UUID]) async {
        guard !isHistoryLockedNow(), !sourceIDs.isEmpty, let context = historyContainer?.mainContext else { return }
        var itemsToPin: [UUID] = []
        report("Couldn\u{2019}t pin the clip.") {
            let fetched = try context.fetch(FetchDescriptor<ClipboardItem>(predicate: #Predicate {
                sourceIDs.contains($0.id)
            }))
            let byID = Dictionary(fetched.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            let lock = secretReveal.collectionLock(locked: AppDefaults.store.value(for: Setting.lockedCollections))
            itemsToPin = sourceIDs.compactMap { byID[$0] }.compactMap { item in
                guard !item.isPinned,
                      secretReveal.concealment(for: item).allowsDrag,
                      lock.admits(collectionID: item.collectionID, in: nil) else { return nil }
                return item.id
            }
        }
        guard !itemsToPin.isEmpty else { return }
        await setPinned(itemsToPin, pinned: true)
    }

    func moveCollection(_ board: Pinboard, direction: Int, among collections: [Pinboard]) {
        guard !isHistoryLockedNow(),
              let context = board.modelContext,
              let currentIndex = collections.firstIndex(where: { $0.id == board.id }) else { return }
        let targetIndex = currentIndex + direction
        guard collections.indices.contains(targetIndex) else { return }
        let visibleOrder = CollectionReorder.order(collections.map(\.id), moving: board.id, toIndex: targetIndex)
        report("Couldn\u{2019}t reorder collections.") {
            let all = try context.fetch(FetchDescriptor<Pinboard>(sortBy: [SortDescriptor(\.sortOrder)]))
            let visibleSet = Set(visibleOrder)
            let hidden = all.map(\.id).filter { !visibleSet.contains($0) }
            let fullOrder = visibleOrder + hidden
            let byID = Dictionary(all.map { ($0.id, $0) }) { first, _ in first }
            let mark = undoHistory?.recordedCount ?? 0
            try withAnimation(Motion.animation(.pestoMove)) {
                try collectionStore(context: context).edit(.reorder, all) {
                    for (offset, id) in fullOrder.enumerated() {
                        byID[id]?.sortOrder = offset
                    }
                }
            }
            offerUndo(since: mark)
        }
    }

    func reorderCollections(fromOffsets source: IndexSet, toOffset destination: Int, among displayed: [Pinboard]) {
        guard !isHistoryLockedNow(), let context = historyContainer?.mainContext else { return }
        var ids = displayed.map(\.id)
        ids.move(fromOffsets: source, toOffset: destination)
        report("Couldn\u{2019}t reorder collections.") {
            let all = try context.fetch(FetchDescriptor<Pinboard>(sortBy: [SortDescriptor(\.sortOrder)]))
            let displayedSet = Set(ids)
            let hidden = all.map(\.id).filter { !displayedSet.contains($0) }
            let finalOrder = ids + hidden
            let byID = Dictionary(all.map { ($0.id, $0) }) { first, _ in first }
            let mark = undoHistory?.recordedCount ?? 0
            try withAnimation(Motion.animation(.pestoMove)) {
                try collectionStore(context: context).edit(.reorder, all) {
                    for (offset, id) in finalOrder.enumerated() {
                        byID[id]?.sortOrder = offset
                    }
                }
            }
            offerUndo(since: mark)
        }
    }

    private func unfileDraggedClips(_ sourceIDs: [UUID]) {
        guard !isHistoryLockedNow(), !sourceIDs.isEmpty, let context = historyContainer?.mainContext else { return }
        report("Couldn\u{2019}t move the clip.") {
            let fetched = try context.fetch(FetchDescriptor<ClipboardItem>(predicate: #Predicate {
                sourceIDs.contains($0.id)
            }))
            let byID = Dictionary(fetched.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            let lock = secretReveal.collectionLock(locked: AppDefaults.store.value(for: Setting.lockedCollections))
            let items = sourceIDs.compactMap { byID[$0] }.filter { item in
                item.collectionID != nil
                    && secretReveal.concealment(for: item).allowsDrag
                    && lock.admits(collectionID: item.collectionID, in: nil)
            }
            guard !items.isEmpty else { return }
            let mark = undoHistory?.recordedCount ?? 0
            moveToCollection(items, collectionID: nil)
            offerUndo(since: mark)
        }
    }

    private func fileDraggedClips(_ sourceIDs: [UUID], into collectionID: UUID) {
        guard !isHistoryLockedNow(), !sourceIDs.isEmpty, let context = historyContainer?.mainContext else { return }
        report("Couldn\u{2019}t move the clip.") {
            let board = try context.fetch(FetchDescriptor<Pinboard>(predicate: #Predicate { $0.id == collectionID }))
                .first
            guard let board, !board.isSmart else { return }
            let fetched = try context.fetch(FetchDescriptor<ClipboardItem>(predicate: #Predicate {
                sourceIDs.contains($0.id)
            }))
            let byID = Dictionary(fetched.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            let lock = secretReveal.collectionLock(locked: AppDefaults.store.value(for: Setting.lockedCollections))
            let targetIsLocked = lock.isLocked(collectionID)
            let items = sourceIDs.compactMap { byID[$0] }.filter { item in
                item.collectionID != collectionID
                    && secretReveal.concealment(for: item).allowsDrag
                    && lock.admits(collectionID: item.collectionID, in: targetIsLocked ? item.collectionID : nil)
            }
            guard !items.isEmpty else { return }
            let mark = undoHistory?.recordedCount ?? 0
            moveToCollection(items, collectionID: collectionID)
            offerUndo(since: mark)
        }
    }

    func moveToCollection(_ item: ClipboardItem, collectionID: UUID?) {
        moveToCollection([item], collectionID: collectionID)
    }

    func moveToCollection(_ items: [ClipboardItem], collectionID: UUID?) {
        guard let context = items.first?.modelContext, !items.isEmpty else { return }
        let moving = items.filter { $0.collectionID != collectionID }
        guard !moving.isEmpty else { return }
        let orders: [Int?] = if let collectionID {
            CollectionOrder.ordersForNewlyAdded(
                count: moving.count, into: collectionID, in: context, excluding: Set(moving.map(\.id))
            )
        } else {
            Array(repeating: nil, count: moving.count)
        }
        let orderByID = Dictionary(uniqueKeysWithValues: zip(moving.map(\.id), orders))
        clipEditor(context: context).edit(moving) {
            $0.collectionID = collectionID
            $0.collectionOrder = orderByID[$0.id].flatMap(\.self)
        }
        if let collectionID, LockedCollections.current().contains(collectionID) {
            let movedIDs = Set(moving.map(\.id))
            for id in movedIDs {
                ThumbnailCache.shared.remove(for: id)
            }
            CardMedia.clearAnimationCache()
            removeClipsFromQuickInsert(ids: movedIDs)
            narrowWidget(removingClipIDs: movedIDs)
        }
    }
}
