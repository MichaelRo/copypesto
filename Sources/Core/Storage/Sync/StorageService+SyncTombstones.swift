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

    func applyTombstone(
        _ record: SyncRecord, pictureAliases: inout [UUID: Set<UUID>]?, summary: inout SyncApplySummary
    ) throws {
        guard let meta = try? record.decodeMetadata(SyncTombstoneRecord.self) else {
            summary.failed += 1
            return
        }
        let stampT = record.stamp
        switch meta.kind {
        case .collection:
            var descriptor = FetchDescriptor<Pinboard>(predicate: #Predicate { $0.id == meta.id })
            descriptor.fetchLimit = 1
            if let board = try modelContext.fetch(descriptor).first, stamp(board.changeClock) <= stampT {
                modelContext.delete(board)
                summary.removed += 1
            }
        case .item:
            try applyItemDeletion(meta, stamp: stampT, pictureAliases: &pictureAliases, summary: &summary)
        }
        try rememberDeletion(id: meta.id, kind: meta.kind, hash: meta.plainHash, stamp: stampT)
        try saveOrRollback()
    }

    private func applyItemDeletion(
        _ meta: SyncTombstoneRecord, stamp stampT: SyncStamp,
        pictureAliases: inout [UUID: Set<UUID>]?, summary: inout SyncApplySummary
    ) throws {
        var candidates: [ClipboardItem] = []
        if let local = try item(id: meta.id) { candidates.append(local) }
        if let hash = meta.plainHash {
            candidates += try twins(plainHash: hash, except: meta.id)
            if pictureAliases == nil { pictureAliases = try indexFoldedPictures() }
            for id in pictureAliases?[meta.id] ?? [] where id != meta.id {
                if let keeper = try item(id: id) { candidates.append(keeper) }
            }
        }
        let removed = candidates.filter { stamp($0.changeClock) <= stampT }
        let ids = Set(removed.map(\.id))
        let aliases = Set(removed.flatMap { $0.metadata.foldedSyncIDs ?? [] })
        guard !ids.isEmpty else { return }
        // Id-only withdrawals must not propagate to independently captured clips.
        if meta.plainHash != nil {
            for id in ids.union(aliases).subtracting([meta.id]) {
                try rememberDeletion(id: id, kind: .item, hash: nil, stamp: stampT)
            }
        }
        summary.removed += try deleteItems(ids: Array(ids), reason: .merged)
    }

    private func indexFoldedPictures() throws -> [UUID: Set<UUID>] {
        let imageType = ClipboardType.image.rawValue
        let pictures = try modelContext.fetch(FetchDescriptor<ClipboardItem>(
            predicate: #Predicate { $0.typeRaw == imageType }
        ))
        var aliases: [UUID: Set<UUID>] = [:]
        for picture in pictures {
            for alias in picture.metadata.foldedSyncIDs ?? [] {
                aliases[alias, default: []].insert(picture.id)
            }
        }
        return aliases
    }

    private func rememberDeletion(
        id: UUID, kind: SyncTombstoneRecord.Kind, hash: String?, stamp stampT: SyncStamp
    ) throws {
        let known = try tombstones(id: id, plainHash: nil).first
        if let known {
            guard stampT > tombstoneStamp(known) else { return }
            known.changeClock = stampT.encoded
            if let hash { known.storePlainHash(hash, encryption: encryption) }
            known.kindRaw = kind.rawValue
            known.syncDirty = false
        } else {
            applyMayHaveTombstones = true
            let row = DeletedItemTombstone(id: id)
            row.changeClock = stampT.encoded
            row.storePlainHash(hash, encryption: encryption)
            row.kindRaw = kind.rawValue
            row.syncDirty = false
            modelContext.insert(row)
        }
    }

    func applyCollection(_ record: SyncRecord, summary: inout SyncApplySummary) throws {
        guard let meta = try? record.decodeMetadata(SyncCollectionRecord.self) else {
            summary.failed += 1
            return
        }
        let stampR = record.stamp
        let dead = try tombstones(id: meta.id, plainHash: nil)
        if dead.contains(where: { tombstoneStamp($0) >= stampR }) {
            summary.ignored += 1
            return
        }
        for row in dead {
            modelContext.delete(row)
        }
        var descriptor = FetchDescriptor<Pinboard>(predicate: #Predicate { $0.id == meta.id })
        descriptor.fetchLimit = 1
        let board: Pinboard
        if let existing = try modelContext.fetch(descriptor).first {
            guard stampR > stamp(existing.changeClock) else {
                summary.ignored += 1
                return
            }
            board = existing
            summary.updated += 1
        } else {
            board = Pinboard(
                id: meta.id,
                name: meta.name,
                symbolName: meta.symbolName,
                colorHex: meta.colorHex,
                sortOrder: meta.sortOrder
            )
            modelContext.insert(board)
            summary.added += 1
        }
        board.name = meta.name
        board.symbolName = meta.symbolName
        board.colorHex = meta.colorHex
        board.sortOrder = meta.sortOrder
        board.isSmart = meta.isSmart
        board.smartPredicateData = meta.smartPredicateData
        board.schemaVersion = meta.schemaVersion
        board.triggerBundleID = meta.triggerBundleID
        board.changeClock = stampR.encoded
        board.syncOrigin = stampR.deviceID
        board.syncFingerprint = board.syncFingerprintValue()
        board.syncDirty = false
        try saveOrRollback()
    }
}
