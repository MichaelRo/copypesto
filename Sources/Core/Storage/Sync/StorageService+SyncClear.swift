// SPDX-License-Identifier: MIT
import Foundation
import SwiftData

extension StorageService {
    private static let clearPageSize = 200
    private static let hashedBytesAtOnce = 8 * 1024 * 1024

    /// Tells the other devices which clips Clear History took (ADR 0017): an ordinary deletion of each clip that was
    /// sent or received, marked as cleared so a backup may still bring the clip back (ADR 0010). Does nothing while
    /// sync is off. Payloads are read through short-lived contexts, so a history of pictures is never held at once.
    func recordClearedTombstones(for items: [ClipboardItem]) throws {
        guard let clock = SyncJournal.clock(for: modelContainer) else { return }
        applyMayHaveTombstones = true
        let shared = items.filter { $0.syncEmittedClock != nil || $0.syncOrigin != nil }
        let cleared = Set(items.map(\.id))
        let livingAliases = try livingClips(among: shared.flatMap { $0.metadata.foldedSyncIDs ?? [] })
        for start in stride(from: 0, to: shared.count, by: Self.clearPageSize) {
            let page = Array(shared[start..<min(start + Self.clearPageSize, shared.count)])
            let survivors = try survivingHolders(of: page).mapValues { $0.subtracting(cleared) }
            let named = page.filter { $0.mayNameItsText && (survivors[$0.contentHash] ?? []).isEmpty }
            let hashes = try plainHashes(of: named)
            for (item, stamp) in zip(page, clock.next(page.count)) {
                let tombstone = DeletedItemTombstone(id: item.id)
                tombstone.kindRaw = DeletedItemTombstone.clearedKind
                tombstone.changeClock = stamp.encoded
                tombstone.syncDirty = true
                tombstone.clearedEditClock = item.editClock
                tombstone.storePlainHash(hashes[item.id], encryption: encryption)
                modelContext.insert(tombstone)
                for alias in item.metadata.foldedSyncIDs ?? []
                    where !cleared.contains(alias) && !livingAliases.contains(alias)
                {
                    upsertSyncTombstone(forID: alias, cleared: true, clearedEdit: item.editClock)
                }
            }
        }
    }

    /// A clear on another device never takes a clip that is pinned or filed here: the person kept it on this one. It
    /// is stamped again, later than the clear, so the devices that dropped it get it back; one that was never sent or
    /// received stays this device's own.
    func keepClearedClip(_ item: ClipboardItem, after deletion: SyncStamp) {
        guard item.syncEmittedClock != nil || item.syncOrigin != nil,
              let clock = SyncJournal.clock(for: modelContainer) else { return }
        item.stampKept(after: deletion, clock: clock)
    }

    /// Whether a clip that is pinned or filed here was kept after what the clearing device knew of it: by the stamps of
    /// both edits when the clip is the cleared one or was folded with it, and always for one that only has its text.
    func outlivesClear(_ item: ClipboardItem, _ meta: SyncTombstoneRecord) -> Bool {
        guard let known = meta.clearedEdit,
              item.id == meta.id || item.metadata.foldedSyncIDs?.contains(meta.id) == true else { return true }
        return stamp(item.editClock) > known
    }

    /// The ids that are clips of their own here. A clip once folded into another can have been edited apart since, and
    /// deleting the other must not name it.
    func livingClips(among ids: [UUID]) throws -> Set<UUID> {
        guard !ids.isEmpty else { return [] }
        return try Set(modelContext.fetch(FetchDescriptor<ClipboardItem>(
            predicate: #Predicate { ids.contains($0.id) }
        )).map(\.id))
    }

    /// The deletions a restore and an import respect: the clips the person deleted one by one, not a cleared history.
    static func deliberatelyDeletedIDs(in context: ModelContext) throws -> Set<UUID> {
        try Set(context.fetch(FetchDescriptor<DeletedItemTombstone>()).filter { !$0.isCleared }.map(\.id))
    }

    private func plainHashes(of clips: [ClipboardItem]) throws -> [UUID: String] {
        var hashes: [UUID: String] = [:]
        for group in Self.groups(of: clips, upTo: Self.hashedBytesAtOnce) {
            try autoreleasepool {
                let context = ModelContext(modelContainer)
                context.autosaveEnabled = false
                let ids = group.map(\.id)
                for clip in try context.fetch(FetchDescriptor<ClipboardItem>(
                    predicate: #Predicate { ids.contains($0.id) }
                )) {
                    hashes[clip.id] = clip.blob?.decryptedData().map(\.sha256Hex)
                }
            }
        }
        return hashes
    }

    /// Splits the clips so that no group holds more than `limit` bytes, unless one clip alone does.
    static func groups(of clips: [ClipboardItem], upTo limit: Int) -> [[ClipboardItem]] {
        var groups: [[ClipboardItem]] = []
        var bytes = 0
        for clip in clips {
            let size = max(clip.byteSize, 0)
            if groups.isEmpty || bytes + size > limit {
                groups.append([])
                bytes = 0
            }
            groups[groups.count - 1].append(clip)
            bytes += size
        }
        return groups
    }
}
