// SPDX-License-Identifier: MIT
import Foundation
import SwiftData

extension StorageService {
    private static let clearPageSize = 200

    /// Tells the other devices which clips Clear History took (ADR 0017): an ordinary deletion of each clip that was
    /// sent or received, marked as cleared so a backup may still bring the clip back (ADR 0010). Does nothing while
    /// sync is off. Payloads are read through short-lived contexts, so a history of pictures is never held at once.
    func recordClearedTombstones(for items: [ClipboardItem]) throws {
        guard let clock = SyncJournal.clock(for: modelContainer) else { return }
        applyMayHaveTombstones = true
        let shared = items.filter { $0.syncEmittedClock != nil || $0.syncOrigin != nil }
        let cleared = Set(items.map(\.id))
        for start in stride(from: 0, to: shared.count, by: Self.clearPageSize) {
            let page = Array(shared[start..<min(start + Self.clearPageSize, shared.count)])
            let survivors = try survivingHolders(of: page).mapValues { $0.subtracting(cleared) }
            let named = page.filter { item in
                (item.sensitivityRaw == nil || item.syncEmittedClock != nil)
                    && (survivors[item.contentHash] ?? []).isEmpty
            }
            let hashes = try plainHashes(of: named.map(\.id))
            for (item, stamp) in zip(page, clock.next(page.count)) {
                let tombstone = DeletedItemTombstone(id: item.id)
                tombstone.kindRaw = DeletedItemTombstone.clearedKind
                tombstone.changeClock = stamp.encoded
                tombstone.syncDirty = true
                tombstone.storePlainHash(hashes[item.id], encryption: encryption)
                modelContext.insert(tombstone)
                for alias in item.metadata.foldedSyncIDs ?? [] where !cleared.contains(alias) {
                    upsertSyncTombstone(forID: alias, cleared: true)
                }
            }
        }
    }

    /// A clear on another device never takes a clip that is pinned or filed here: the person kept it on this one. It
    /// is stamped again, later than the clear, so the devices that dropped it get it back.
    func keepClearedClip(_ item: ClipboardItem) {
        guard let clock = SyncJournal.clock(for: modelContainer) else { return }
        item.syncFingerprint = item.syncFingerprintValue()
        item.changeClock = clock.next().encoded
        item.syncDirty = true
    }

    /// The deletions a restore and an import respect: the clips the person deleted one by one, not a cleared history.
    static func deliberatelyDeletedIDs(in context: ModelContext) throws -> Set<UUID> {
        try Set(context.fetch(FetchDescriptor<DeletedItemTombstone>()).filter { !$0.isCleared }.map(\.id))
    }

    private func plainHashes(of ids: [UUID]) throws -> [UUID: String] {
        let context = ModelContext(modelContainer)
        context.autosaveEnabled = false
        let clips = try context.fetch(FetchDescriptor<ClipboardItem>(predicate: #Predicate { ids.contains($0.id) }))
        var hashes: [UUID: String] = [:]
        for clip in clips {
            autoreleasepool { hashes[clip.id] = clip.blob?.decryptedData().map(\.sha256Hex) }
        }
        return hashes
    }
}
