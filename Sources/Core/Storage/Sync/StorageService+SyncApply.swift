// SPDX-License-Identifier: MIT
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
        try await applySync(records, blob: blob, removals: SyncRemovalTally())
    }

    func applySync(
        _ records: [SyncRecord], blob: @Sendable (String) -> Data?, removals: SyncRemovalTally
    ) async throws
    -> SyncApplySummary {
        var summary = SyncApplySummary()
        let generation = historyWipeGeneration
        var pictureAliases: [UUID: Set<UUID>]?
        applyMayHaveTombstones = ((try? modelContext.fetchCount(FetchDescriptor<DeletedItemTombstone>())) ?? 1) > 0
        let clock = SyncJournal.clock(for: modelContainer)
        try await SyncJournal.$isApplyingRemote.withValue(true) {
            for (position, record) in records.sorted(by: { $0.stamp < $1.stamp }).enumerated() {
                if position % Self.appliedBetweenPauses == Self.appliedBetweenPauses - 1 {
                    // A long run of deletions never waits by itself, and a new copy must not wait for all of them.
                    await Task.yield()
                    pictureAliases = nil
                }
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
                case .tombstone:
                    try removals.add(applyTombstone(record, pictureAliases: &pictureAliases, summary: &summary))
                case .collection: try applyCollection(record, summary: &summary)
                case .curation, .pasteCounts, .enroll, .rekey: summary.ignored += 1
                }
            }
        }
        return summary
    }

    private static let appliedBetweenPauses = 50

    func stamp(_ encoded: String?) -> SyncStamp {
        encoded.flatMap(SyncStamp.init(encoded:)) ?? .origin
    }

    func tombstoneStamp(_ row: DeletedItemTombstone) -> SyncStamp {
        row.changeClock.flatMap(SyncStamp.init(encoded:))
            ?? SyncStamp(wallMillis: SyncStamp.millis(row.deletedAt), counter: 0, deviceID: "")
    }

    func item(id: UUID) throws -> ClipboardItem? {
        var descriptor = FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }

    func twins(plainHash: String, except id: UUID) throws -> [ClipboardItem] {
        let forms = ContentHash.candidates(for: plainHash, key: try? encryption.loadOrCreateKey())
        return try modelContext.fetch(FetchDescriptor<ClipboardItem>(
            predicate: #Predicate { forms.contains($0.contentHash) && $0.id != id },
            sortBy: [SortDescriptor(\.timestamp, order: .reverse), SortDescriptor(\.sequenceNumber, order: .reverse)]
        ))
    }

    struct RemoteApply {
        let meta: SyncItemRecord
        let payload: Data
        let stamp: SyncStamp
        /// When this device deleted the clip the record brings back.
        let ownDeletion: SyncStamp?

        var clearsOwnTombstone: Bool {
            ownDeletion != nil
        }

        var edit: SyncStamp {
            meta.editStamp(in: stamp)
        }
    }

    /// Settles the stamps after a record about a clip this device has: the later edit's stamp stays with the clip, and
    /// so does the later change's. An edit made here that the record's sender did not have goes out again under a stamp
    /// later than the record, for the devices that go by the record alone.
    func settle(_ item: ClipboardItem, stamp stampR: SyncStamp, edit: SyncStamp) {
        let held = stamp(item.editClock)
        if stampR > stamp(item.changeClock) {
            let clock = SyncJournal.clock(for: modelContainer)
            let latestEdit = max(held, edit)
            markApplied(item, stamp: stampR)
            item.setEditedClock(latestEdit < stampR ? latestEdit.encoded : nil)
            if let clock, held > edit, held.deviceID == clock.deviceID {
                item.changeClock = clock.next().encoded
                item.syncDirty = true
            }
        } else if edit > held {
            // Taken into a record this device wrote later, for a re-copy. Its log would go on saying that record
            // without
            // the edit, and a version that goes by the record alone would lose the edit it made.
            if let clock = SyncJournal.clock(for: modelContainer),
               stamp(item.changeClock).deviceID == clock.deviceID
            {
                item.changeClock = clock.next().encoded
                item.syncDirty = true
            }
            item.setEditedClock(edit.encoded)
        }
        item.syncFingerprint = item.syncFingerprintValue()
    }

    private func markApplied(_ item: ClipboardItem, stamp: SyncStamp) {
        item.changeClock = stamp.encoded
        item.syncOrigin = stamp.deviceID
        item.syncFingerprint = item.syncFingerprintValue()
        item.syncDirty = false
        item.syncEmittedClock = stamp.encoded
    }

    func applyCuration(
        _ curation: SyncCuration,
        to item: ClipboardItem,
        preservingMergedNote: Bool = false
    ) throws {
        item.customTitle = curation.customTitle
        if !preservingMergedNote { item.userNote = curation.userNote }
        item.tags = curation.tags
        item.customSymbolName = curation.customSymbolName
        item.mark = curation.mark
        item.collectionOrder = curation.collectionOrder
        item.collectionID = curation.collectionID
        item.isPinned = curation.isPinned
        item.expiresAt = curation.expiresAt
        if let isNSFW = curation.isNSFW {
            // A record may cover a clip here, never uncover one the person covered on this device (ADR 0003).
            item.isNSFW = isNSFW || item.isAlwaysCovered
        }
        try adoptCarriedSensitivity(curation.sensitivity, on: item)
    }

    /// A clip hidden on the sending device is hidden here (ADR 0003). This device's own verdict wins when it has one;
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
        item.updateMetadata { $0.signature = nil
            $0.entityHint = nil
        }
        recognizedTexts.delete(ids: [item.id])
        ThumbnailService.invalidate(id: item.id)
        BarcodeDetector.invalidate(id: item.id)
        similarity.remove(item.id)
        lastItemStore.clear(ifItemID: item.id)
        StorageCachePurge.clearPlaintextMemos()
    }

    /// A clip this device holds under the record's id is that clip, whatever its text: an edit can give two clips one
    /// text, and both stay (ADR 0016). Otherwise a clip is the same clip on every device when its text is the same
    /// (its plain SHA-256), whatever id each device gave it, so two Macs that copied the same words never disagree
    /// about which one is "the" clip; this device keeps its own id.
    private func applyItem(
        _ record: SyncRecord, blob: @Sendable (String) -> Data?, summary: inout SyncApplySummary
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
        let ownDeletion = dead.filter { $0.id == meta.id }.map(tombstoneStamp).max()

        let known = try item(id: meta.id)
        let same: ClipboardItem? = if let known {
            holds(meta.plainHash, known) ? known : nil
        } else {
            try twins(plainHash: meta.plainHash, except: meta.id).first
        }
        if let same {
            if ownDeletion != nil { try deleteOwnTombstones(id: meta.id) }
            try foldExactDuplicate(same, meta: meta, stampR: stampR, summary: &summary)
            return
        }
        let payload = verifiedPayload ?? meta.blobName.flatMap(blob) ?? record.payload
        guard !payload.isEmpty else {
            summary.failed += 1
            return
        }
        let remote = RemoteApply(
            meta: meta, payload: payload, stamp: stampR, ownDeletion: ownDeletion
        )
        if known == nil, try await foldRemoteLookalike(remote, summary: &summary) {
            return
        }
        if let known {
            try await updateEditedItem(known, remote, summary: &summary)
        } else {
            try await insertRemote(remote)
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
        adoptCopiedAgain(meta.curation.copiedAgainAt, on: same)
        let edit = meta.editStamp(in: stampR)
        let isLaterEdit = edit > stamp(same.editClock)
        let textState = textConflictCheck(local: same, remoteMeta: meta, remoteStamp: stampR)
        applyTextCausalState(
            to: same,
            versions: textState.mergedVersions,
            winningTextEdit: meta.textEditStamp(in: stampR)
        )
        let noteResult = reconcileUserNote(
            on: same, curation: meta.curation, remoteStamp: stampR, remoteEdit: edit, isLaterEdit: isLaterEdit
        )
        let remoteStampNewer = stampR > stamp(same.changeClock)
        guard isLaterEdit || remoteStampNewer || noteResult.noteChanged else {
            if modelContext.hasChanges { try saveOrRollback() }
            summary.ignored += 1
            return
        }
        if isLaterEdit { try applyCuration(meta.curation, to: same, preservingMergedNote: noteResult.preserveLocalNote)
        }
        settle(same, stamp: stampR, edit: edit)
        if noteResult.noteChanged || (isLaterEdit && noteResult.preserveLocalNote),
           remoteStampNewer,
           let clock = SyncJournal.clock(for: modelContainer)
        {
            same.stampEdit(clock.next())
        }
        try saveOrRollback()
        summary.updated += 1
    }

    /// A re-copy counts even in a record whose edits lose to this device's. The clip's fingerprint follows, so taking
    /// it is not mistaken for a change made here and sent back.
    func adoptCopiedAgain(_ date: Date?, on item: ClipboardItem) {
        let wasSettled = item.syncFingerprint == item.syncFingerprintValue()
        item.adoptCopiedAgain(date)
        if wasSettled { item.syncFingerprint = item.syncFingerprintValue() }
    }

    func deleteOwnTombstones(id: UUID) throws {
        // A later record undoes this clip's own deletion; a deletion of the same text under another id stays, so an
        // older record of that text cannot come back.
        let descriptor = FetchDescriptor<DeletedItemTombstone>(predicate: #Predicate { $0.id == id })
        for row in try modelContext.fetch(descriptor) {
            modelContext.delete(row)
        }
    }

    private func foldRemoteLookalike(
        _ remote: RemoteApply,
        summary: inout SyncApplySummary
    ) async throws
    -> Bool {
        let (meta, payload, stampR) = (remote.meta, remote.payload, remote.stamp)
        guard let lookalikeID = try await remoteLookalikePicture(meta: meta, payload: payload),
              let initialLookalike = try item(id: lookalikeID), !initialLookalike.isDeleted else { return false }
        let willUpgradeGIF = remote.edit > stamp(initialLookalike.editClock)
            && initialLookalike.metadata.foldedSyncIDs?.contains(meta.id) == true
            && meta.mimeType == "com.compuserve.gif"
            && Self.canReplaceStill(initialLookalike, with: payload)
        let gifSignals = willUpgradeGIF ? await MediaDecoding.current.pictureSignals(from: payload) : nil
        let gifDimensions = willUpgradeGIF ? await MediaDecoding.current.pixelDimensions(of: payload) : nil

        guard let liveLookalike = try item(id: lookalikeID), !liveLookalike.isDeleted else { return false }
        do {
            if remote.clearsOwnTombstone { try deleteOwnTombstones(id: meta.id) }
            let wasFolded = liveLookalike.metadata.foldedSyncIDs?.contains(meta.id) == true
            recordFoldedSyncID(meta.id, on: liveLookalike)
            liveLookalike.adoptFirstCopy(meta.curation.copiedAt ?? meta.timestamp)
            reconcileStaleRemoteCapture(liveLookalike, with: meta)
            adoptCopiedAgain(meta.curation.copiedAgainAt, on: liveLookalike)
            var replacedStill = false
            let isLaterEdit = remote.edit > stamp(liveLookalike.editClock)
            let noteResult = reconcileUserNote(
                on: liveLookalike, curation: meta.curation, remoteStamp: stampR, remoteEdit: remote.edit,
                isLaterEdit: isLaterEdit
            )
            if isLaterEdit {
                if wasFolded, meta.mimeType == "com.compuserve.gif" {
                    replacedStill = try replaceStillWithGIF(
                        liveLookalike, data: payload, signals: gifSignals, dimensions: gifDimensions
                    )
                }
                try applyCuration(meta.curation, to: liveLookalike, preservingMergedNote: noteResult.preserveLocalNote)
            }
            let remoteStampNewer = stampR > stamp(liveLookalike.changeClock)
            if isLaterEdit || remoteStampNewer {
                let effectiveStamp = max(stampR, stamp(liveLookalike.changeClock))
                settle(liveLookalike, stamp: effectiveStamp, edit: remote.edit)
                if remoteStampNewer, noteResult.noteChanged || (isLaterEdit && noteResult.preserveLocalNote),
                   let clock = SyncJournal.clock(for: modelContainer)
                {
                    liveLookalike.stampEdit(clock.next())
                }
            } else if noteResult.noteChanged {
                liveLookalike.syncFingerprint = liveLookalike.syncFingerprintValue()
            }
            if modelContext.hasChanges { try saveOrRollback() }
            if replacedStill {
                ThumbnailService.invalidate(id: liveLookalike.id)
                BarcodeDetector.invalidate(id: liveLookalike.id)
            }
            summary.folded += 1
            return true
        } catch {
            modelContext.rollback()
            throw error
        }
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
        _ remote: RemoteApply,
        summary: inout SyncApplySummary
    ) async throws {
        let (meta, payload, stampR) = (remote.meta, remote.payload, remote.stamp)
        let textState = textConflictCheck(local: known, remoteMeta: meta, remoteStamp: stampR)
        let remoteTextWins = textState.remoteTextWins(remoteEdit: remote.edit, localEditClock: stamp(known.editClock))
        guard remoteTextWins else {
            try await applyLosingRemoteEdit(known, remote: remote, textState: textState, summary: &summary)
            return
        }
        let knownID = known.id
        let localConflictSpec = textState.isConcurrent
            ? localConflictCopySpec(from: known, losingEdit: textState.localEdit)
            : nil
        let willUpgradeGIF = meta.mimeType == "com.compuserve.gif" && Self.canReplaceStill(known, with: payload)
        let gifSignals = willUpgradeGIF ? await MediaDecoding.current.pictureSignals(from: payload) : nil
        let gifDimensions = willUpgradeGIF ? await MediaDecoding.current.pixelDimensions(of: payload) : nil
        guard let liveKnown = try item(id: knownID), !liveKnown.isDeleted else { return }

        if meta.mimeType == "com.compuserve.gif",
           try replaceStillWithGIF(liveKnown, data: payload, signals: gifSignals, dimensions: gifDimensions)
        {
            do {
                if remote.clearsOwnTombstone { try deleteOwnTombstones(id: meta.id) }
                liveKnown.adoptFirstCopy(meta.curation.copiedAt ?? meta.timestamp)
                liveKnown.adoptCopiedAgain(meta.curation.copiedAgainAt)
                let noteResult = reconcileUserNote(
                    on: liveKnown, curation: meta.curation, remoteStamp: stampR, remoteEdit: remote.edit,
                    isLaterEdit: true
                )
                try applyCuration(meta.curation, to: liveKnown, preservingMergedNote: noteResult.preserveLocalNote)
                settle(liveKnown, stamp: stampR, edit: remote.edit)
                try saveOrRollback()
            } catch {
                modelContext.rollback()
                throw error
            }
            ThumbnailService.invalidate(id: liveKnown.id)
            BarcodeDetector.invalidate(id: liveKnown.id)
        } else if let text = Self.editableText(payload, mimeType: meta.mimeType, of: liveKnown) {
            try await applyWinningTextReplacement(
                text: text, remote: remote,
                textState: textState, localConflictSpec: localConflictSpec, summary: &summary
            )
        } else {
            try deleteItems(ids: [meta.id], reason: .merged)
            try await insertRemote(remote, keepsSameText: true, checksLookalikePicture: false)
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
        _ remote: RemoteApply,
        keepsSameText: Bool = false,
        checksLookalikePicture: Bool = true
    ) async throws {
        let (meta, payload, stamp) = (remote.meta, remote.payload, remote.stamp)
        // Remote inserts run with `recordsLocalCapture: false` so they never read or touch `lastIngestedHash` or
        // `lastInsertedClip`, even when a local copy interleaves across `await`s inside `insert`.
        let textual: Set = ["public.utf8-plain-text", "public.url", "public.file-url"]
        let insertedClip = try await insert(
            PasteboardCapture(
                typeIdentifier: meta.mimeType, payload: payload,
                payloadString: textual.contains(meta.mimeType) ? String(data: payload, encoding: .utf8) : nil,
                frontmostBundleID: meta.sourceBundleID, timestamp: meta.timestamp, contentHash: meta.plainHash,
                isRemote: meta.isRemote, isConcealed: false
            ),
            preferredItemID: meta.id,
            options: .remote(
                knownNSFW: meta.curation.isNSFW,
                keepsSameText: keepsSameText,
                checksLookalikePicture: checksLookalikePicture
            )
        )
        guard let inserted = try insertedClip?.item ?? item(id: meta.id) else { return }
        do {
            if remote.clearsOwnTombstone { try deleteOwnTombstones(id: meta.id) }
            if let arrived = meta.sourceAppName, !arrived.isEmpty,
               inserted.sourceAppName == nil || inserted.sourceAppName == SourceAppRecord.unknownDisplayName
            {
                // This device cannot name the app (iOS, or a Mac without it): keep the name the sender knew.
                inserted.sourceAppName = arrived
            }
            inserted.sourceDominantColorHex = Self.adoptedSourceColor(
                current: inserted.sourceDominantColorHex, arrived: meta.sourceColorHex
            )
            try applyCuration(meta.curation, to: inserted)
            applyTextCausalState(
                to: inserted,
                versions: SyncVersionVector.sanitized(meta.textVersions),
                winningTextEdit: meta.textEditStamp(in: stamp)
            )
            let noteVersions = SyncVersionVector.sanitized(meta.curation.noteVersions)
            if !noteVersions.isEmpty || meta.curation.noteEdited != nil {
                inserted.updateMetadata {
                    if !noteVersions.isEmpty { $0.noteVersions = noteVersions }
                    if let noteEdited = meta.curation.noteEdited {
                        $0.noteEditedClock = min(noteEdited, stamp).encoded
                    }
                }
            }
            inserted.adoptFirstCopy(meta.curation.copiedAt)
            inserted.adoptCopiedAgain(meta.curation.copiedAgainAt)
            inserted.syncArrived = true
            markApplied(inserted, stamp: stamp)
            // Edits from before this device's deletion went with it; one made after it still counts.
            let edit = max(remote.edit, remote.ownDeletion ?? remote.edit)
            inserted.setEditedClock(edit < stamp ? edit.encoded : nil)
            try saveOrRollback()
        } catch {
            modelContext.rollback()
            throw error
        }
        insertedClip?.finish()
    }

    private func recordFoldedSyncID(_ remoteID: UUID, on item: ClipboardItem) {
        guard remoteID != item.id else { return }
        var existing = item.metadata.foldedSyncIDs ?? []
        guard !existing.contains(remoteID) else { return }
        existing.append(remoteID)
        item.updateMetadata { $0.foldedSyncIDs = existing }
    }

    private func remoteLookalikePicture(meta: SyncItemRecord, payload: Data) async throws -> UUID? {
        guard clipboardType(for: meta.mimeType, payloadString: nil).0 == .image,
              let probed = await PictureFingerprint.ingestImage(payload, readingSignals: false) else { return nil }
        let (pixelWidth, pixelHeight, readings) = (probed.width, probed.height, probed.readings)
        let fingerprint = readings.fingerprint
        guard let perceptualHash = readings.hash else { return nil }
        if meta.mimeType == "com.compuserve.gif" {
            let imageType = ClipboardType.image.rawValue
            let sameFirstFrame = FetchDescriptor<ClipboardItem>(predicate: #Predicate {
                $0.typeRaw == imageType && $0.perceptualHash == perceptualHash
            })
            if let keeper = try modelContext.fetch(sameFirstFrame).first(where: {
                $0.metadata.foldedSyncIDs?.contains(meta.id) == true
            }) { return keeper.id }
        }
        return await perceptualDuplicate(
            of: perceptualHash, payload: payload, fingerprint: fingerprint,
            pixelWidth: pixelWidth, pixelHeight: pixelHeight
        )
    }
}
