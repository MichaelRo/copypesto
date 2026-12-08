// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation
import ImageIO
import SwiftData

public struct SyncApplySummary: Equatable, Sendable {
    public var added = 0
    public var updated = 0
    public var removed = 0
    public var folded = 0
    public var ignored = 0
    public var failed = 0
    public var clockRefused = 0

    public init() {}
}

extension StorageService {
    /// Applies what other Macs wrote, oldest stamp first, through the same `ingest` a restore uses (so sealing, masking
    /// and classification are the Mac's own). Each record is a whole statement with a stamp: the later stamp wins per
    /// clip and per collection, a deletion beats an older edit and loses to a later one, and two clips with the same
    /// text fold into the one with the earliest stamp. Applying a record twice, or in any order, ends in the same
    /// place.
    /// `blob` reads a payload that is a file beside the log. Saves made here keep the remote stamps.
    public func applySync(_ records: [SyncRecord], blob: @Sendable (String) -> Data? = { _ in
        nil
    }) async throws -> SyncApplySummary {
        var summary = SyncApplySummary()
        let generation = historyWipeGeneration
        var pictureAliases: [UUID: Set<UUID>]?
        applyMayHaveTombstones = ((try? modelContext.fetchCount(FetchDescriptor<DeletedItemTombstone>())) ?? 1) > 0
        let clock = SyncJournal.clock(for: modelContainer)
        try await SyncJournal.$isApplyingRemote.withValue(true) {
            for record in records.sorted(by: { $0.stamp < $1.stamp }) {
                // A segment applied in part is not marked as read, so it is applied again (to the same end) later.
                try Task.checkCancellation()
                try checkHistoryWipe(generation)
                do { try clock?.observe(record.stamp) } catch {
                    summary.failed += 1
                    summary.clockRefused += 1
                    continue
                }
                switch record.kind {
                case .item:
                    // Applying an item can add a fold and yield the actor to other history changes.
                    pictureAliases = nil
                    try await applyItem(record, blob: blob, summary: &summary)
                case .tombstone: try applyTombstone(record, pictureAliases: &pictureAliases, summary: &summary)
                case .collection: try applyCollection(record, summary: &summary)
                case .curation, .pasteCounts, .enroll, .rekey: summary.ignored += 1
                }
            }
        }
        return summary
    }

    private func stamp(_ encoded: String?) -> SyncStamp {
        encoded.flatMap(SyncStamp.init(encoded:)) ?? .origin
    }

    private func tombstones(id: UUID, plainHash: String?) throws -> [DeletedItemTombstone] {
        guard applyMayHaveTombstones else { return [] }
        var found = try modelContext.fetch(FetchDescriptor<DeletedItemTombstone>(predicate: #Predicate { $0.id == id }))
        if let plainHash {
            found += try modelContext.fetch(FetchDescriptor<DeletedItemTombstone>(
                predicate: #Predicate { $0.plainHash == plainHash && $0.id != id }
            ))
        }
        return found
    }

    private func tombstoneStamp(_ row: DeletedItemTombstone) -> SyncStamp {
        row.changeClock.flatMap(SyncStamp.init(encoded:))
            ?? SyncStamp(wallMillis: SyncStamp.millis(row.deletedAt), counter: 0, deviceID: "")
    }

    private func item(id: UUID) throws -> ClipboardItem? {
        var descriptor = FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }

    private func twins(plainHash: String, except id: UUID) throws -> [ClipboardItem] {
        let forms = ContentHash.candidates(for: plainHash, key: try? encryption.loadOrCreateKey())
        return try modelContext.fetch(FetchDescriptor<ClipboardItem>(
            predicate: #Predicate { forms.contains($0.contentHash) && $0.id != id },
            sortBy: [SortDescriptor(\.timestamp, order: .reverse), SortDescriptor(\.sequenceNumber, order: .reverse)]
        ))
    }

    private func markApplied(_ item: ClipboardItem, stamp: SyncStamp) {
        item.changeClock = stamp.encoded
        item.syncOrigin = stamp.deviceID
        item.syncFingerprint = item.syncFingerprintValue()
        item.syncDirty = false
        item.syncEmittedClock = stamp.encoded
    }

    private func apply(_ curation: SyncCuration, to item: ClipboardItem) throws {
        item.customTitle = curation.customTitle
        item.userNote = curation.userNote
        item.tags = curation.tags
        item.customSymbolName = curation.customSymbolName
        item.mark = curation.mark
        item.collectionOrder = curation.collectionOrder
        item.collectionID = curation.collectionID
        item.isPinned = curation.isPinned
        item.expiresAt = curation.expiresAt
        if let isNSFW = curation.isNSFW {
            // A record may cover a clip here, never uncover one the person covered on this device (ADR 0093).
            item.isNSFW = isNSFW || item.isAlwaysCovered
        }
        try adoptCarriedSensitivity(curation.sensitivity, on: item)
    }

    /// A clip hidden on the sending device is hidden here (ADR 0092). This device's own verdict wins when it has one;
    /// otherwise the carried category is taken, an unknown one as a secret the person hid. It only ever adds: a record
    /// with no category never shows a clip, and only the person's Not a Secret does, behind authentication. That
    /// choice, made here, also outlasts a later record that still says hidden, for the categories it may relax; a card
    /// number or a key found by its shape is taken whatever was chosen. Nothing here teaches a rule, and a picture's
    /// recognized text goes with the reveal it would have been.
    private func adoptCarriedSensitivity(_ carried: String?, on item: ClipboardItem) throws {
        guard let carried, item.sensitivityRaw == nil else { return }
        let parsed = SensitivityCategory(rawValue: carried)
        let category = parsed.flatMap { $0 == .credential ? nil : $0 } ?? .markedSecret
        if category.canBeShownByChoice, item.metadata.shownByChoice == true
            || learnedRules.applied().contains(.notSecretValue, item.contentHash)
        {
            return
        }
        let mask = category == .markedSecret
            ? SensitiveContentDetector.markedSecret
            : SensitiveContentDetector.Result(
                category: category, maskedPreview: SensitiveContentDetector.localizedMask(for: category)
            )
        try applySensitivity(mask, preview: mask.maskedPreview, to: item)
        item.embeddingData = nil
        item.updateMetadata { $0.signature = nil }
        recognizedTexts.delete(ids: [item.id])
        similarity.remove(item.id)
        lastItemStore.clear(ifItemID: item.id)
        PreviewTextCache.shared.clear()
    }

    private func curation(of item: ClipboardItem) -> SyncCuration {
        var curation = SyncCuration()
        let metadata = item.metadata
        curation.customTitle = metadata.customTitle
        curation.userNote = metadata.userNote
        curation.tags = metadata.tags
        curation.customSymbolName = metadata.customSymbolName
        curation.mark = metadata.mark
        curation.collectionOrder = metadata.collectionOrder
        curation.collectionID = item.collectionID
        curation.isPinned = item.isPinned
        curation.expiresAt = item.expiresAt
        curation.isNSFW = item.isNSFW
        curation.sensitivity = item.syncSensitivity
        return curation
    }

    private func plainHash(of item: ClipboardItem) -> String? {
        item.blob?.decryptedData().map { Data(SHA256.hash(data: $0)).hexString }
    }

    /// A clip this device holds under the record's id is that clip, whatever its text: an edit can give two clips one
    /// text, and both stay (ADR 0053). Otherwise a clip is the same clip on every device when its text is the same
    /// (its plain SHA-256), whatever id each device gave it, so two Macs that copied the same words never disagree
    /// about which one is "the" clip; this device keeps its own id.
    private func applyItem(
        _ record: SyncRecord,
        blob: @Sendable (String) -> Data?,
        summary: inout SyncApplySummary
    ) async throws {
        guard let meta = try? record.decodeMetadata(SyncItemRecord.self) else {
            summary.failed += 1
            return
        }
        let stampR = record.stamp
        let verifiedPayload: Data?
        let payloadKind = clipboardType(for: meta.mimeType, payloadString: nil).type
        if skipSensitiveMedia(), payloadKind == .image {
            guard let data = try await verifiedSyncPicture(
                meta, record: record, blob: blob, summary: &summary
            ) else { return }
            verifiedPayload = data
        } else {
            do {
                verifiedPayload = try verifiedSyncLinkPayload(meta, record: record, blob: blob, kind: payloadKind)
            } catch is MediaAdmissionError {
                summary.ignored += 1
                return
            }
        }
        let dead = try tombstones(id: meta.id, plainHash: meta.plainHash)
        if dead.contains(where: { tombstoneStamp($0) >= stampR }) {
            summary.ignored += 1
            return
        }
        // A later record undoes this clip's own deletion; a deletion of the same text under another id stays, so an
        // older record of that text cannot come back.
        for row in dead where row.id == meta.id {
            modelContext.delete(row)
        }

        let known = try item(id: meta.id)
        let same: ClipboardItem? = if let known {
            holds(meta.plainHash, known) ? known : nil
        } else {
            try twins(plainHash: meta.plainHash, except: meta.id).first
        }
        if let same {
            try foldExactDuplicate(same, meta: meta, stampR: stampR, summary: &summary)
            return
        }
        let payload = verifiedPayload ?? meta.blobName.flatMap(blob) ?? record.payload
        guard !payload.isEmpty else {
            summary.failed += 1
            return
        }
        if known == nil, try foldRemoteLookalike(meta: meta, payload: payload, stampR: stampR, summary: &summary) {
            return
        }
        if let known {
            try await updateEditedItem(known, meta: meta, payload: payload, stampR: stampR, summary: &summary)
        } else {
            try await insertRemote(meta, payload: payload, stamp: stampR)
            summary.added += 1
        }
    }

    private func verifiedSyncLinkPayload(
        _ meta: SyncItemRecord, record: SyncRecord, blob: @Sendable (String) -> Data?, kind: ClipboardType
    ) throws
    -> Data? {
        guard skipExplicitLinks(), kind != .image, kind != .file else { return nil }
        let data = meta.blobName.flatMap(blob) ?? record.payload
        if let text = String(bytes: data, encoding: .utf8), ContentClassifier.classify(text: text).type == .url {
            if meta.curation.isNSFW == true { throw MediaAdmissionError.explicitLink }
            try verifyLink(text)
        }
        return data
    }

    private func verifiedSyncPicture(
        _ meta: SyncItemRecord, record: SyncRecord, blob: @Sendable (String) -> Data?, summary: inout SyncApplySummary
    ) async throws
    -> Data? {
        let incomingStamp = record.stamp
        let deletionWins = try tombstones(id: meta.id, plainHash: meta.plainHash)
            .contains { tombstoneStamp($0) >= incomingStamp }
        guard meta.curation.isNSFW != true, !deletionWins else {
            summary.ignored += 1
            return nil
        }
        let data = meta.blobName.flatMap(blob) ?? record.payload
        guard !data.isEmpty else {
            summary.failed += 1
            return nil
        }
        let generation = historyWipeGeneration
        do {
            try await verifyPicture(data)
            try checkHistoryWipe(generation)
            return data
        } catch is MediaAdmissionError {
            summary.ignored += 1
            return nil
        }
    }

    private func foldExactDuplicate(
        _ same: ClipboardItem,
        meta: SyncItemRecord,
        stampR: SyncStamp,
        summary: inout SyncApplySummary
    ) throws {
        recordFoldedSyncID(meta.id, on: same)
        // The earliest first copy wins whatever order records arrive in, so it is taken even from a record whose
        // edits lose to this Mac's.
        same.adoptFirstCopy(meta.curation.copiedAt ?? meta.timestamp)
        reconcileStaleRemoteCapture(same, with: meta)
        guard stampR > stamp(same.changeClock) else {
            if modelContext.hasChanges { try saveOrRollback() }
            summary.ignored += 1
            return
        }
        try apply(meta.curation, to: same)
        markApplied(same, stamp: stampR)
        try saveOrRollback()
        summary.updated += 1
    }

    private func foldRemoteLookalike(
        meta: SyncItemRecord,
        payload: Data,
        stampR: SyncStamp,
        summary: inout SyncApplySummary
    ) throws
    -> Bool {
        guard let lookalike = try remoteLookalikePicture(meta: meta, payload: payload) else { return false }
        let wasFolded = lookalike.metadata.foldedSyncIDs?.contains(meta.id) == true
        recordFoldedSyncID(meta.id, on: lookalike)
        lookalike.adoptFirstCopy(meta.curation.copiedAt ?? meta.timestamp)
        reconcileStaleRemoteCapture(lookalike, with: meta)
        var replacedStill = false
        if stampR > stamp(lookalike.changeClock) {
            if wasFolded, meta.mimeType == "com.compuserve.gif" {
                replacedStill = try replaceStillWithGIF(lookalike, data: payload)
            }
            try apply(meta.curation, to: lookalike)
            markApplied(lookalike, stamp: stampR)
        }
        if modelContext.hasChanges { try saveOrRollback() }
        if replacedStill { ThumbnailService.invalidate(id: lookalike.id) }
        summary.folded += 1
        return true
    }

    /// If this device only held a stale Universal Clipboard copy stamped at app-open time, restore the original
    /// non-remote copy time and source metadata from the authoritative synced record.
    private func reconcileStaleRemoteCapture(_ item: ClipboardItem, with meta: SyncItemRecord) {
        guard item.isRemote, !meta.isRemote, meta.timestamp < item.timestamp else { return }
        item.bringToFront(at: meta.timestamp)
        item.isRemote = false
        item.sourceBundleID = meta.sourceBundleID
        if let arrived = meta.sourceAppName, !arrived.isEmpty {
            item.sourceAppName = arrived
        } else {
            item.sourceAppName = nil
        }
        item.sourceDominantColorHex = Self.adoptedSourceColor(current: nil, arrived: meta.sourceColorHex)
    }

    private func updateEditedItem(
        _ known: ClipboardItem,
        meta: SyncItemRecord,
        payload: Data,
        stampR: SyncStamp,
        summary: inout SyncApplySummary
    ) async throws {
        // The same clip with new text (an edit, a snippet edited, text appended): the old text goes, the new text
        // comes, even when another clip here holds it.
        guard stampR > stamp(known.changeClock) else {
            summary.ignored += 1
            return
        }
        if meta.mimeType == "com.compuserve.gif", try replaceStillWithGIF(known, data: payload) {
            known.adoptFirstCopy(meta.curation.copiedAt ?? meta.timestamp)
            try apply(meta.curation, to: known)
            markApplied(known, stamp: stampR)
            try saveOrRollback()
            ThumbnailService.invalidate(id: known.id)
        } else if let text = Self.editableText(payload, mimeType: meta.mimeType, of: known) {
            // Replaced in place, so what only this device holds about the clip stays with it.
            known.adoptFirstCopy(meta.curation.copiedAt ?? meta.timestamp)
            try replaceText(
                of: known, with: text, plainHash: meta.plainHash, key: try? encryption.loadOrCreateKey(),
                mimeType: meta.mimeType
            ) { item in
                try apply(meta.curation, to: item)
                markApplied(item, stamp: stampR)
            }
        } else {
            try deleteItems(ids: [meta.id], reason: .merged)
            try await insertRemote(meta, payload: payload, stamp: stampR, keepsSameText: true)
        }
        summary.updated += 1
    }

    private static func editableText(_ payload: Data, mimeType: String, of item: ClipboardItem) -> String? {
        guard ["public.utf8-plain-text", "public.url"].contains(mimeType),
              TextEditOutcome.isEditable(type: item.type, analysisPending: item.analysisPending),
              let text = String(data: payload, encoding: .utf8),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return text
    }

    private func holds(_ plainHash: String, _ item: ClipboardItem) -> Bool {
        ContentHash.candidates(for: plainHash, key: try? encryption.loadOrCreateKey()).contains(item.contentHash)
    }

    private func insertRemote(
        _ meta: SyncItemRecord, payload: Data, stamp: SyncStamp, keepsSameText: Bool = false
    ) async throws {
        // The two-second echo guard and the double ⌘C echo are about this device's own copies: what sync puts in is
        // neither swallowed by them nor counted as the latest local copy afterwards.
        let localIngest = (hash: lastIngestedHash, clip: lastInsertedClip)
        lastIngestedHash = nil
        defer {
            lastIngestedHash = localIngest.hash
            lastInsertedClip = localIngest.clip
            pendingRemotePostIngest = nil
        }
        let textual: Set = ["public.utf8-plain-text", "public.url", "public.file-url"]
        try await ingest(
            PasteboardCapture(
                typeIdentifier: meta.mimeType, payload: payload,
                payloadString: textual.contains(meta.mimeType) ? String(data: payload, encoding: .utf8) : nil,
                frontmostBundleID: meta.sourceBundleID, timestamp: meta.timestamp, contentHash: meta.plainHash,
                isRemote: meta.isRemote, isConcealed: false
            ),
            preferredItemID: meta.id, rewritesText: false, popsLookalikePicture: false,
            bumpsExistingDuplicate: false, keepsSameText: keepsSameText,
            knownNSFW: meta.curation.isNSFW, commit: false
        )
        let inserted = modelContext.insertedModelsArray.lazy
            .compactMap { $0 as? ClipboardItem }
            .first { $0.id == meta.id }
        guard let inserted = try inserted ?? item(id: meta.id) else { return }
        if let arrived = meta.sourceAppName, !arrived.isEmpty,
           inserted.sourceAppName == nil || inserted.sourceAppName == SourceAppRecord.unknownDisplayName
        {
            // This device cannot name the app (iOS, or a Mac without it): keep the name the sender knew.
            inserted.sourceAppName = arrived
        }
        inserted.sourceDominantColorHex = Self.adoptedSourceColor(
            current: inserted.sourceDominantColorHex, arrived: meta.sourceColorHex
        )
        try apply(meta.curation, to: inserted)
        inserted.adoptFirstCopy(meta.curation.copiedAt)
        markApplied(inserted, stamp: stamp)
        try saveOrRollback()
        pendingRemotePostIngest?()
    }

    private func recordFoldedSyncID(_ remoteID: UUID, on item: ClipboardItem) {
        guard remoteID != item.id else { return }
        var existing = item.metadata.foldedSyncIDs ?? []
        guard !existing.contains(remoteID) else { return }
        existing.append(remoteID)
        item.updateMetadata { $0.foldedSyncIDs = existing }
    }

    private func remoteLookalikePicture(meta: SyncItemRecord, payload: Data) throws -> ClipboardItem? {
        guard clipboardType(for: meta.mimeType, payloadString: nil).0 == .image,
              let source = CGImageSourceCreateWithData(
                  payload as CFData, [kCGImageSourceShouldCache: false] as CFDictionary
              ) else { return nil }
        let props = CGImageSourceCopyPropertiesAtIndex(
            source, 0, [kCGImageSourceShouldCache: false] as CFDictionary
        ) as? [CFString: Any]
        let pixelWidth = props?[kCGImagePropertyPixelWidth] as? Int
        let pixelHeight = props?[kCGImagePropertyPixelHeight] as? Int
        let readings = PictureFingerprint.withCoarseHash(imageData: payload, readingSignals: false)
        let fingerprint = readings.fingerprint
        guard let perceptualHash = readings.hash else { return nil }
        if meta.mimeType == "com.compuserve.gif" {
            let imageType = ClipboardType.image.rawValue
            let sameFirstFrame = FetchDescriptor<ClipboardItem>(predicate: #Predicate {
                $0.typeRaw == imageType && $0.perceptualHash == perceptualHash
            })
            if let keeper = try modelContext.fetch(sameFirstFrame).first(where: {
                $0.metadata.foldedSyncIDs?.contains(meta.id) == true
            }) { return keeper }
        }
        return perceptualDuplicate(
            of: perceptualHash, payload: payload, fingerprint: fingerprint,
            pixelWidth: pixelWidth, pixelHeight: pixelHeight
        )
    }

    private func applyTombstone(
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
            known.plainHash = hash ?? known.plainHash
            known.kindRaw = kind.rawValue
            known.syncDirty = false
        } else {
            applyMayHaveTombstones = true
            let row = DeletedItemTombstone(id: id)
            row.changeClock = stampT.encoded
            row.plainHash = hash
            row.kindRaw = kind.rawValue
            row.syncDirty = false
            modelContext.insert(row)
        }
    }

    private func applyCollection(_ record: SyncRecord, summary: inout SyncApplySummary) throws {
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
