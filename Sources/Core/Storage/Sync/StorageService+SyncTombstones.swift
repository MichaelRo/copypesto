// SPDX-License-Identifier: MIT
import Foundation
import SwiftData

extension StorageService {
    /// The tombstone for a clip the person deleted. With sync on it also carries the plain SHA-256 of the text (read
    /// before the clip and its blob go) and a stamp, so another Mac removes its own copy of the same text too; unless a
    /// clip that stays here holds that text (an edit made it so, ADR 0016), or the text is a secret this device kept to
    /// itself, when only the id goes.
    func syncTombstone(for item: ClipboardItem, textStays: Bool) -> DeletedItemTombstone {
        let tombstone = stampedTombstone(id: item.id, kind: .item)
        guard tombstone.changeClock != nil else { return tombstone }
        if item.mayNameItsText, !textStays {
            let plain = item.blob?.decryptedData().map(\.sha256Hex)
            tombstone.storePlainHash(plain, encryption: encryption)
        }
        return tombstone
    }

    func stampedTombstone(id: UUID, kind: SyncTombstoneRecord.Kind) -> DeletedItemTombstone {
        applyMayHaveTombstones = true
        let tombstone = DeletedItemTombstone(id: id)
        guard let clock = SyncJournal.clock(for: modelContainer) else { return tombstone }
        tombstone.kindRaw = kind.rawValue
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
        stampedTombstone(id: id, kind: .item)
    }

    func upsertSyncTombstone(forID id: UUID, cleared: Bool = false, clearedEdit: String? = nil) {
        applyMayHaveTombstones = true
        var descriptor = FetchDescriptor<DeletedItemTombstone>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        if let existing = try? modelContext.fetch(descriptor).first {
            guard let clock = SyncJournal.clock(for: modelContainer) else { return }
            if !cleared { existing.kindRaw = SyncTombstoneRecord.Kind.item.rawValue }
            existing.clearedEditClock = clearedEdit
            existing.changeClock = clock.next().encoded
            existing.syncDirty = true
        } else {
            let tombstone = syncTombstone(forID: id)
            if cleared { tombstone.kindRaw = DeletedItemTombstone.clearedKind }
            tombstone.clearedEditClock = clearedEdit
            modelContext.insert(tombstone)
        }
    }

    func recordUserDeletionTombstones(for doomed: [ClipboardItem], survivors: [String: Set<UUID>]) throws {
        let doomedIDs = Set(doomed.map(\.id))
        let living = try livingClips(among: doomed.flatMap { $0.metadata.foldedSyncIDs ?? [] })
        var foldedAliasIDs: [UUID] = []
        var seenFolded = doomedIDs
        for item in doomed {
            let textStays = !(survivors[item.contentHash] ?? []).isEmpty
            modelContext.insert(syncTombstone(for: item, textStays: textStays))
            for foldedID in item.metadata.foldedSyncIDs ?? []
                where !living.contains(foldedID) && seenFolded.insert(foldedID).inserted
            {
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
        stampedTombstone(id: id, kind: .collection)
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

    /// Returns how many clips the deletion took.
    func applyTombstone(
        _ record: SyncRecord, pictureAliases: inout [UUID: Set<UUID>]?, summary: inout SyncApplySummary
    ) throws
    -> Int {
        guard let meta = try? record.decodeMetadata(SyncTombstoneRecord.self) else {
            summary.failed += 1
            return 0
        }
        var clips = 0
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
            clips = try applyItemDeletion(meta, stamp: stampT, pictureAliases: &pictureAliases)
            summary.removed += clips
        }
        try rememberDeletion(meta, stamp: stampT)
        try saveOrRollback()
        return clips
    }

    private func applyItemDeletion(
        _ meta: SyncTombstoneRecord, stamp stampT: SyncStamp, pictureAliases: inout [UUID: Set<UUID>]?
    ) throws
    -> Int {
        var candidates: [ClipboardItem] = []
        if let local = try item(id: meta.id) { candidates.append(local) }
        if let hash = meta.plainHash {
            candidates += try twins(plainHash: hash, except: meta.id)
            if pictureAliases == nil { pictureAliases = try indexFoldedPictures() }
            for id in pictureAliases?[meta.id] ?? [] where id != meta.id {
                if let keeper = try item(id: id) { candidates.append(keeper) }
            }
        }
        restateRecopies(among: candidates, after: stampT)
        var removed = candidates.filter { stamp($0.changeClock) <= stampT }
        if meta.cleared == true {
            let kept = try clipsClearKeeps(among: removed).filter { outlivesClear($0, meta) }
            kept.forEach { keepClearedClip($0, after: stampT) }
            removed.removeAll { clip in kept.contains { $0.id == clip.id } }
        }
        let ids = Set(removed.map(\.id))
        guard !ids.isEmpty else { return 0 }
        let folded = Set(removed.flatMap { $0.metadata.foldedSyncIDs ?? [] })
        let aliases = try folded.subtracting(livingClips(among: Array(folded)))
        // Id-only withdrawals must not propagate to independently captured clips.
        if meta.plainHash != nil {
            for id in ids.union(aliases).subtracting([meta.id]) {
                try rememberDeletion(
                    SyncTombstoneRecord(
                        id: id, kind: .item, cleared: meta.cleared, clearedEdit: meta.clearedEdit
                    ),
                    stamp: stampT
                )
            }
        }
        return try deleteItems(ids: Array(ids), reason: .merged)
    }

    /// A clip this device copied again after a deletion elsewhere stays, and its edits are older than that deletion.
    /// The devices that had deleted it know none of them, so this one says the whole clip again.
    private func restateRecopies(among clips: [ClipboardItem], after deletion: SyncStamp) {
        guard let clock = SyncJournal.clock(for: modelContainer) else { return }
        for clip in clips where stamp(clip.editClock) <= deletion {
            let change = stamp(clip.changeClock)
            if change > deletion, change.deviceID == clock.deviceID {
                clip.stampKept(after: deletion, clock: clock)
            }
        }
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

    private func rememberDeletion(_ meta: SyncTombstoneRecord, stamp stampT: SyncStamp) throws {
        let kind = meta.cleared == true ? DeletedItemTombstone.clearedKind : meta.kind.rawValue
        let known = try tombstones(id: meta.id, plainHash: nil).first
        if let known {
            guard stampT > tombstoneStamp(known) else { return }
            known.changeClock = stampT.encoded
            known.clearedEditClock = meta.clearedEdit?.encoded
            if let hash = meta.plainHash { known.storePlainHash(hash, encryption: encryption) }
            // A clip the person deleted by itself stays deleted for a restore, whatever clears came after.
            if meta.cleared != true { known.kindRaw = kind }
            known.syncDirty = false
        } else {
            applyMayHaveTombstones = true
            let row = DeletedItemTombstone(id: meta.id)
            row.changeClock = stampT.encoded
            row.clearedEditClock = meta.clearedEdit?.encoded
            row.storePlainHash(meta.plainHash, encryption: encryption)
            row.kindRaw = kind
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
        var descriptor = FetchDescriptor<Pinboard>(predicate: #Predicate { $0.id == meta.id })
        descriptor.fetchLimit = 1
        let board: Pinboard
        if let existing = try modelContext.fetch(descriptor).first {
            guard stampR > stamp(existing.changeClock) else {
                summary.ignored += 1
                return
            }
            for row in dead {
                modelContext.delete(row)
            }
            board = existing
            summary.updated += 1
        } else {
            for row in dead {
                modelContext.delete(row)
            }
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

    func recordFoldedSyncID(_ remoteID: UUID, on item: ClipboardItem) {
        guard remoteID != item.id else { return }
        var existing = item.metadata.foldedSyncIDs ?? []
        guard !existing.contains(remoteID) else { return }
        existing.append(remoteID)
        item.updateMetadata { $0.foldedSyncIDs = existing }
    }

    func remoteLookalikePicture(meta: SyncItemRecord, payload: Data) async throws -> UUID? {
        guard clipboardType(for: meta.mimeType, payloadString: nil).0 == .image,
              let probed = await PictureFingerprint.ingestImage(payload, readingSignals: false),
              let perceptualHash = probed.readings.hash else { return nil }
        if meta.mimeType == "com.compuserve.gif" {
            let imageType = ClipboardType.image.rawValue
            let sameFirstFrame = FetchDescriptor<ClipboardItem>(predicate: #Predicate {
                $0.typeRaw == imageType && $0.perceptualHash == perceptualHash
            })
            if let keeper = try modelContext.fetch(sameFirstFrame)
                .first(where: { $0.metadata.foldedSyncIDs?.contains(meta.id) == true })
            { return keeper.id }
        }
        return await perceptualDuplicate(
            of: perceptualHash, payload: payload, fingerprint: probed.readings.fingerprint,
            pixelWidth: probed.width, pixelHeight: probed.height
        )
    }
}
