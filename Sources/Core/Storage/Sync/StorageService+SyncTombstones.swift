// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation
import SwiftData

extension StorageService {
    /// The tombstone for a clip the person deleted. With sync on it also carries the plain SHA-256 of the text (read
    /// before the clip and its blob go) and a stamp, so another Mac removes its own copy of the same text too; unless a
    /// clip that stays here holds that text (an edit made it so, ADR 0016), when only the id goes.
    func syncTombstone(for item: ClipboardItem, textStays: Bool) -> DeletedItemTombstone {
        applyMayHaveTombstones = true
        let tombstone = DeletedItemTombstone(id: item.id)
        guard let clock = SyncJournal.clock(for: modelContainer) else { return tombstone }
        tombstone.kindRaw = "item"
        if item.sensitivityRaw == nil || item.syncEmittedClock != nil, !textStays {
            let plain = item.blob?.decryptedData().map { Data(SHA256.hash(data: $0)).hexString }
            tombstone.storePlainHash(plain, encryption: encryption)
        }
        tombstone.changeClock = clock.next().encoded
        tombstone.syncDirty = true
        return tombstone
    }

    /// The clips outside `doomed` that hold the text of a clip in it, by content hash, in one fetch.
    func survivingHolders(of doomed: [ClipboardItem]) throws -> [String: Set<UUID>] {
        let doomedIDs = Set(doomed.map(\.id))
        let hashes = Array(Set(doomed.map(\.contentHash)))
        let holders = try modelContext.fetch(FetchDescriptor<ClipboardItem>(
            predicate: #Predicate { hashes.contains($0.contentHash) }
        )).filter { !doomedIDs.contains($0.id) }
        return Dictionary(grouping: holders, by: \.contentHash).mapValues { Set($0.map(\.id)) }
    }

    func syncTombstone(forID id: UUID) -> DeletedItemTombstone {
        applyMayHaveTombstones = true
        let tombstone = DeletedItemTombstone(id: id)
        guard let clock = SyncJournal.clock(for: modelContainer) else { return tombstone }
        tombstone.kindRaw = "item"
        tombstone.changeClock = clock.next().encoded
        tombstone.syncDirty = true
        return tombstone
    }

    func upsertSyncTombstone(forID id: UUID) {
        applyMayHaveTombstones = true
        var descriptor = FetchDescriptor<DeletedItemTombstone>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        if let existing = try? modelContext.fetch(descriptor).first {
            guard let clock = SyncJournal.clock(for: modelContainer) else { return }
            existing.kindRaw = "item"
            existing.changeClock = clock.next().encoded
            existing.syncDirty = true
        } else {
            modelContext.insert(syncTombstone(forID: id))
        }
    }

    func recordUserDeletionTombstones(for doomed: [ClipboardItem], survivors: [String: Set<UUID>]) {
        let doomedIDs = Set(doomed.map(\.id))
        var foldedAliasIDs: [UUID] = []
        var seenFolded = doomedIDs
        for item in doomed {
            let textStays = !(survivors[item.contentHash] ?? []).isEmpty
            modelContext.insert(syncTombstone(for: item, textStays: textStays))
            for foldedID in item.metadata.foldedSyncIDs ?? [] where seenFolded.insert(foldedID).inserted {
                foldedAliasIDs.append(foldedID)
            }
        }
        for foldedID in foldedAliasIDs {
            upsertSyncTombstone(forID: foldedID)
        }
    }

    func tombstones(id: UUID, plainHash: String?) throws -> [DeletedItemTombstone] {
        guard applyMayHaveTombstones else { return [] }
        var found = try modelContext.fetch(FetchDescriptor<DeletedItemTombstone>(predicate: #Predicate { $0.id == id }))
        if let plainHash {
            let keyed = (try? encryption.loadOrCreateKey()).map { ContentHash.stored(plainHash, key: $0) }
            if let keyed {
                found += try modelContext.fetch(FetchDescriptor<DeletedItemTombstone>(
                    predicate: #Predicate { ($0.keyedHash == keyed || $0.plainHash == plainHash) && $0.id != id }
                ))
            } else {
                found += try modelContext.fetch(FetchDescriptor<DeletedItemTombstone>(
                    predicate: #Predicate { $0.plainHash == plainHash && $0.id != id }
                ))
            }
        }
        return found
    }

    func syncCollectionTombstone(id: UUID) -> DeletedItemTombstone {
        applyMayHaveTombstones = true
        let tombstone = DeletedItemTombstone(id: id)
        guard let clock = SyncJournal.clock(for: modelContainer) else { return tombstone }
        tombstone.kindRaw = "collection"
        tombstone.changeClock = clock.next().encoded
        tombstone.syncDirty = true
        return tombstone
    }

    /// Launch migration (ADR 0002): converts legacy unkeyed `DeletedItemTombstone.plainHash` columns into keyed
    /// lookup hashes plus AES-GCM sealed plain hashes and clears the plaintext column.
    func sealTombstoneHashes() throws -> (sealed: Int, failed: Int) {
        let rows = try modelContext.fetch(FetchDescriptor<DeletedItemTombstone>(
            predicate: #Predicate { $0.plainHash != nil }
        ))
        guard !rows.isEmpty else { return (0, 0) }
        var sealed = 0
        var failed = 0
        for row in rows {
            guard let plain = row.plainHash else { continue }
            row.storePlainHash(plain, encryption: encryption)
            if row.sealedPlainHash != nil, row.keyedHash != nil, row.plainHash == nil {
                sealed += 1
            } else {
                // Restore the legacy column only when the key was unavailable so the migration stays `.incomplete`
                // and retries once the key opens.
                row.plainHash = plain
                failed += 1
            }
        }
        try saveOrRollback()
        return (sealed, failed)
    }
}
