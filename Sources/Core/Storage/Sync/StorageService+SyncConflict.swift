// SPDX-License-Identifier: MIT
import Foundation
import SwiftData

/// Concurrent text-edit conflict copies and in-place `userNote` merging during sync apply (ADR 0017).
extension StorageService {
    struct ConflictCopySpec {
        let originalID: UUID
        let losingEdit: SyncStamp
        let text: String
        let mimeType: String
        let plainHash: String
        let timestamp: Date
        let copiedAt: Date?
        let sourceBundleID: String?
        let sourceAppName: String?
        let sourceColorHex: String?
        let isRemote: Bool
        let curation: SyncCuration
        let preserveAlwaysCovered: Bool
        let isAuthorOnThisDevice: Bool
    }

    struct TextConflictState {
        let order: SyncVersionVector.Order?
        let localEdit: SyncStamp
        let remoteEdit: SyncStamp
        let mergedVersions: [String: UInt64]

        var isConcurrent: Bool {
            order == .concurrent
        }

        func remoteTextWins(remoteEdit: SyncStamp, localEditClock: SyncStamp) -> Bool {
            switch order {
            case .after: false
            case .before: true
            case .concurrent: self.remoteEdit >= localEdit
            case .equal, nil: remoteEdit > localEditClock
            }
        }
    }

    /// Compares causal text version vectors (returning `.after`/`.before`/`.concurrent` when both sides carry vectors,
    /// or `nil` for legacy records without vectors) and computes the merged vector.
    func textConflictCheck(
        local: ClipboardItem,
        remoteMeta: SyncItemRecord,
        remoteStamp: SyncStamp
    )
    -> TextConflictState {
        let localVersions = SyncVersionVector.sanitized(local.metadata.textVersions)
        let localEdit = stamp(local.metadata.textEditedClock ?? local.editClock)
        let remoteEdit = remoteMeta.textEditStamp(in: remoteStamp) ?? remoteMeta.editStamp(in: remoteStamp)
        guard let remoteRawVersions = remoteMeta.textVersions else {
            return TextConflictState(
                order: nil, localEdit: localEdit, remoteEdit: remoteEdit, mergedVersions: localVersions
            )
        }
        let remoteVersions = SyncVersionVector.sanitized(remoteRawVersions)
        let merged = SyncVersionVector.merged(localVersions, remoteVersions)
        let order: SyncVersionVector.Order? = !localVersions.isEmpty || !remoteVersions.isEmpty
            ? SyncVersionVector.compare(localVersions, remoteVersions) : nil
        return TextConflictState(
            order: order, localEdit: localEdit, remoteEdit: remoteEdit, mergedVersions: merged
        )
    }

    /// Records the merged text causal metadata on `item` without triggering extra dirty writes.
    func applyTextCausalState(
        to item: ClipboardItem,
        versions: [String: UInt64],
        winningTextEdit: SyncStamp?
    ) {
        let sanitized = SyncVersionVector.sanitized(versions)
        let targetVersions: [String: UInt64]? = sanitized.isEmpty ? nil : sanitized
        let existing = item.metadata
        let existingEdit = existing.textEditedClock.flatMap(SyncStamp.init(encoded:))
        let latestEdit = [existingEdit, winningTextEdit].compactMap(\.self).max()
        let targetEdit = latestEdit?.encoded ?? existing.textEditedClock
        guard existing.textVersions != targetVersions || existing.textEditedClock != targetEdit else { return }
        item.updateMetadata {
            $0.textVersions = targetVersions
            if let targetEdit { $0.textEditedClock = targetEdit }
        }
    }

    /// Reconciles `userNote` between `item` and an incoming `curation` using causal note version vectors when present.
    /// Returns `(preserveLocalNote, noteChanged)`:
    /// - `preserveLocalNote` is true when `applyCuration` must NOT overwrite `item.userNote` (either because the local
    ///   note causally dominates `.after`, or because concurrent edits were already merged into `item.userNote`).
    /// - `noteChanged` is true when `item.userNote` was mutated by this reconciliation.
    func reconcileUserNote(
        on item: ClipboardItem,
        curation: SyncCuration,
        remoteStamp: SyncStamp,
        remoteEdit: SyncStamp,
        isLaterEdit: Bool
    )
    -> (preserveLocalNote: Bool, noteChanged: Bool) {
        guard let remoteRawVersions = curation.noteVersions else {
            return (false, false)
        }
        let localVersions = SyncVersionVector.sanitized(item.metadata.noteVersions)
        let remoteVersions = SyncVersionVector.sanitized(remoteRawVersions)
        let mergedVersions = SyncVersionVector.merged(localVersions, remoteVersions)
        let localNoteStamp = stamp(item.metadata.noteEditedClock ?? item.editClock)
        let remoteNoteStamp = curation.noteEdited.map { min($0, remoteStamp) } ?? remoteEdit
        let order: SyncVersionVector.Order? = !localVersions.isEmpty || !remoteVersions.isEmpty
            ? SyncVersionVector.compare(localVersions, remoteVersions) : nil

        switch order {
        case .after:
            // Local note strictly dominates remote: never roll back on a later curation-only edit.
            if !mergedVersions.isEmpty, item.metadata.noteVersions != mergedVersions {
                item.updateMetadata { $0.noteVersions = mergedVersions }
            }
            return (true, false)
        case .before:
            let changed = item.userNote != curation.userNote
            let targetVersions: [String: UInt64]? = mergedVersions.isEmpty ? item.metadata.noteVersions : mergedVersions
            let targetClock = curation.noteEdited.map { min($0, remoteStamp).encoded } ?? item.metadata.noteEditedClock
            if changed || item.metadata.noteVersions != targetVersions || item.metadata.noteEditedClock != targetClock {
                item.updateMetadata {
                    $0.userNote = curation.userNote
                    $0.noteVersions = targetVersions
                    $0.noteEditedClock = targetClock
                }
            }
            return (true, changed)
        case .concurrent:
            let remoteWins = remoteNoteStamp >= localNoteStamp
            let merged = SyncVersionVector.mergeNotes(
                winning: remoteWins ? curation.userNote : item.userNote,
                losing: remoteWins ? item.userNote : curation.userNote
            )
            let changed = item.userNote != merged
            let targetVersions: [String: UInt64]? = mergedVersions.isEmpty ? nil : mergedVersions
            let targetClock = max(localNoteStamp, remoteNoteStamp).encoded
            if changed || item.metadata.noteVersions != targetVersions || item.metadata.noteEditedClock != targetClock {
                item.updateMetadata {
                    $0.userNote = merged
                    $0.noteVersions = targetVersions
                    $0.noteEditedClock = targetClock
                }
            }
            return (true, changed)
        case .equal, nil:
            let targetVersions: [String: UInt64]? = mergedVersions.isEmpty ? item.metadata.noteVersions : mergedVersions
            let targetClock = isLaterEdit
                ? (curation.noteEdited.map { min($0, remoteStamp).encoded } ?? item.metadata.noteEditedClock)
                : item.metadata.noteEditedClock
            if item.metadata.noteVersions != targetVersions || item.metadata.noteEditedClock != targetClock {
                item.updateMetadata {
                    $0.noteVersions = targetVersions
                    $0.noteEditedClock = targetClock
                }
            }
            return (false, false)
        }
    }

    /// Builds a conflict-copy specification preserving the local clip's text when a remote concurrent edit wins.
    func localConflictCopySpec(
        from item: ClipboardItem,
        losingEdit: SyncStamp
    )
    -> ConflictCopySpec? {
        guard let blob = item.blob,
              let payload = blob.decryptedData(),
              let text = String(data: payload, encoding: .utf8),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let meta = item.metadata
        var curation = SyncCuration()
        curation.customTitle = Self.conflictCopyTitle(base: meta.customTitle)
        curation.userNote = meta.userNote
        curation.tags = meta.tags
        curation.customSymbolName = meta.customSymbolName
        curation.mark = meta.mark
        curation.collectionID = item.collectionID
        curation.collectionOrder = meta.collectionOrder
        curation.copiedAt = meta.copiedAt ?? item.timestamp
        curation.isPinned = item.isPinned
        curation.expiresAt = item.expiresAt
        curation.isNSFW = item.isNSFW
        curation.sensitivity = item.syncSensitivity
        let ownDeviceID = SyncJournal.clock(for: modelContainer)?.deviceID
        return ConflictCopySpec(
            originalID: item.id,
            losingEdit: losingEdit,
            text: text,
            mimeType: blob.mimeType,
            plainHash: payload.sha256Hex,
            timestamp: item.timestamp,
            copiedAt: meta.copiedAt ?? item.timestamp,
            sourceBundleID: item.sourceBundleID,
            sourceAppName: item.sourceAppName,
            sourceColorHex: item.sourceDominantColorHex,
            isRemote: item.isRemote,
            curation: curation,
            preserveAlwaysCovered: item.isAlwaysCovered,
            isAuthorOnThisDevice: ownDeviceID != nil && losingEdit.deviceID == ownDeviceID
        )
    }

    /// Builds a conflict-copy specification preserving an incoming remote clip's text when the local edit wins.
    func remoteConflictCopySpec(
        from meta: SyncItemRecord,
        payload: Data,
        losingEdit: SyncStamp,
        localItem: ClipboardItem
    )
    -> ConflictCopySpec? {
        guard let text = String(data: payload, encoding: .utf8),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        var curation = meta.curation
        curation.customTitle = Self.conflictCopyTitle(base: meta.curation.customTitle)
        // Never move a conflict copy out of a locked collection or weaken local covering (ADR 0003, ADR 0017).
        if let localCollection = localItem.collectionID {
            let locked = LockedCollections.current()
            let localIsLocked = locked.contains(localCollection)
            let remoteIsLocked = curation.collectionID.map { locked.contains($0) } ?? false
            if curation.collectionID == nil || (localIsLocked && !remoteIsLocked) {
                curation.collectionID = localCollection
            }
        }
        if localItem.isNSFW { curation.isNSFW = true }
        if curation.sensitivity == nil { curation.sensitivity = localItem.syncSensitivity }
        let ownDeviceID = SyncJournal.clock(for: modelContainer)?.deviceID
        return ConflictCopySpec(
            originalID: meta.id,
            losingEdit: losingEdit,
            text: text,
            mimeType: meta.mimeType,
            plainHash: payload.sha256Hex,
            timestamp: meta.timestamp,
            copiedAt: meta.curation.copiedAt ?? meta.timestamp,
            sourceBundleID: meta.sourceBundleID,
            sourceAppName: meta.sourceAppName,
            sourceColorHex: meta.sourceColorHex,
            isRemote: meta.isRemote,
            curation: curation,
            preserveAlwaysCovered: localItem.isAlwaysCovered,
            isAuthorOnThisDevice: ownDeviceID != nil && losingEdit.deviceID == ownDeviceID
        )
    }

    /// Materializes a deterministic conflict copy if it does not already exist and has not been deleted at or after
    /// `losingEdit`. Only the device that authored `losingEdit` marks the copy dirty to emit into its own sync log
    /// (single-emitter rule); every other device materializes it locally under `losingEdit` with `syncDirty = false`.
    @discardableResult
    func materializeConflictCopy(_ spec: ConflictCopySpec) async throws -> Bool {
        let conflictID = SyncVersionVector.conflictCopyID(originalID: spec.originalID, losingEdit: spec.losingEdit)
        if try item(id: conflictID) != nil { return false }
        let dead = try tombstones(id: conflictID, plainHash: nil)
        if dead.contains(where: { tombstoneStamp($0) >= spec.losingEdit }) { return false }

        let payload = Data(spec.text.utf8)
        let insertedClip = try await insert(
            PasteboardCapture(
                typeIdentifier: spec.mimeType,
                payload: payload,
                payloadString: spec.text,
                frontmostBundleID: spec.sourceBundleID,
                timestamp: spec.timestamp,
                contentHash: spec.plainHash,
                isRemote: spec.isRemote,
                isConcealed: false
            ),
            preferredItemID: conflictID,
            options: .remote(
                knownNSFW: spec.curation.isNSFW,
                keepsSameText: true,
                checksLookalikePicture: false
            )
        )
        guard let inserted = try insertedClip?.item ?? item(id: conflictID) else { return false }
        do {
            if let arrived = spec.sourceAppName, !arrived.isEmpty,
               inserted.sourceAppName == nil || inserted.sourceAppName == SourceAppRecord.unknownDisplayName
            {
                inserted.sourceAppName = arrived
            }
            inserted.sourceDominantColorHex = Self.adoptedSourceColor(
                current: inserted.sourceDominantColorHex, arrived: spec.sourceColorHex
            )
            if spec.preserveAlwaysCovered {
                inserted.updateMetadata { $0.alwaysCovered = true }
                inserted.isNSFW = true
            }
            try applyCuration(spec.curation, to: inserted, preservingMergedNote: false)
            inserted.adoptFirstCopy(spec.copiedAt)
            if spec.isAuthorOnThisDevice {
                inserted.syncArrived = false
                inserted.changeClock = spec.losingEdit.encoded
                inserted.syncOrigin = spec.losingEdit.deviceID
                inserted.syncFingerprint = inserted.syncFingerprintValue()
                inserted.syncDirty = true
            } else {
                inserted.syncArrived = true
                inserted.changeClock = spec.losingEdit.encoded
                inserted.syncOrigin = spec.losingEdit.deviceID
                inserted.syncFingerprint = inserted.syncFingerprintValue()
                inserted.syncDirty = false
                inserted.syncEmittedClock = spec.losingEdit.encoded
            }
            try saveOrRollback()
        } catch {
            modelContext.rollback()
            throw error
        }
        insertedClip?.finish()
        return true
    }

    static func conflictCopyTitle(base: String?) -> String {
        let label = String(localized: "Conflict copy")
        let trimmed = base?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if trimmed.isEmpty { return label }
        if trimmed.hasSuffix("(\(label))") { return trimmed }
        return "\(trimmed) (\(label))"
    }

    func applyLosingRemoteEdit(
        _ known: ClipboardItem,
        remote: RemoteApply,
        textState: TextConflictState,
        summary: inout SyncApplySummary
    ) async throws {
        let (meta, payload, stampR) = (remote.meta, remote.payload, remote.stamp)
        let conflictSpec = textState.isConcurrent
            ? remoteConflictCopySpec(
                from: meta, payload: payload, losingEdit: textState.remoteEdit, localItem: known
            )
            : nil
        if let conflictSpec, try await materializeConflictCopy(conflictSpec) {
            summary.added += 1
        }
        // Re-fetch after awaiting `materializeConflictCopy` so actor reentrancy never mutates a deleted model.
        guard let refreshed = try item(id: meta.id), !refreshed.isDeleted else { return }
        if remote.clearsOwnTombstone { try deleteOwnTombstones(id: meta.id) }

        let remoteCurationWins = remote.edit > stamp(refreshed.editClock)
        applyTextCausalState(
            to: refreshed, versions: textState.mergedVersions, winningTextEdit: textState.localEdit
        )
        let noteResult = reconcileUserNote(
            on: refreshed, curation: meta.curation, remoteStamp: stampR, remoteEdit: remote.edit,
            isLaterEdit: remoteCurationWins
        )
        if remoteCurationWins {
            try applyCuration(meta.curation, to: refreshed, preservingMergedNote: noteResult.preserveLocalNote)
        }

        let remoteStampNewer = stampR > stamp(refreshed.changeClock)
        let localKeptDifferentState = remoteStampNewer
            && (textState.order == .after || textState.isConcurrent || noteResult.noteChanged)
        if remoteStampNewer || remoteCurationWins {
            adoptCopiedAgain(meta.curation.copiedAgainAt, on: refreshed)
            let effectiveStamp = max(stampR, stamp(refreshed.changeClock))
            settle(refreshed, stamp: effectiveStamp, edit: remote.edit)
            // Local winning text or merged note survived a higher remote stamp: re-emit under our clock so
            // compaction and future joiners see the converged clip.
            if localKeptDifferentState, let clock = SyncJournal.clock(for: modelContainer) {
                refreshed.stampEdit(clock.next())
            }
            summary.updated += 1
        } else if noteResult.noteChanged {
            refreshed.syncFingerprint = refreshed.syncFingerprintValue()
            summary.updated += 1
        } else {
            summary.ignored += 1
        }
        if modelContext.hasChanges { try saveOrRollback() }
    }

    func applyWinningTextReplacement(
        text: String,
        remote: RemoteApply,
        textState: TextConflictState,
        localConflictSpec: ConflictCopySpec?,
        summary: inout SyncApplySummary
    ) async throws {
        let (meta, stampR) = (remote.meta, remote.stamp)
        if let localConflictSpec, try await materializeConflictCopy(localConflictSpec) {
            summary.added += 1
        }
        guard let refreshedKnown = try item(id: meta.id), !refreshedKnown.isDeleted else { return }
        do {
            if remote.clearsOwnTombstone { try deleteOwnTombstones(id: meta.id) }
            refreshedKnown.adoptFirstCopy(meta.curation.copiedAt ?? meta.timestamp)
            refreshedKnown.adoptCopiedAgain(meta.curation.copiedAgainAt)
            let remoteCurationWins = remote.edit > stamp(refreshedKnown.editClock)
            let noteResult = reconcileUserNote(
                on: refreshedKnown, curation: meta.curation, remoteStamp: stampR, remoteEdit: remote.edit,
                isLaterEdit: remoteCurationWins
            )
            try replaceText(
                of: refreshedKnown, with: text, plainHash: meta.plainHash, key: try? encryption.loadOrCreateKey(),
                mimeType: meta.mimeType
            ) { item in
                let remoteStampNewer = stampR > stamp(item.changeClock)
                if remoteCurationWins {
                    try applyCuration(meta.curation, to: item, preservingMergedNote: noteResult.preserveLocalNote)
                }
                applyTextCausalState(
                    to: item, versions: textState.mergedVersions, winningTextEdit: textState.remoteEdit
                )
                settle(item, stamp: stampR, edit: remote.edit)
                let needsRebroadcast = !remoteCurationWins
                    || (remoteStampNewer && (noteResult.noteChanged || noteResult.preserveLocalNote))
                if needsRebroadcast, let clock = SyncJournal.clock(for: modelContainer) {
                    // Remote text won while local curation was newer, or concurrent notes merged: emit converged state
                    // once.
                    item.stampEdit(clock.next())
                }
            }
        } catch {
            modelContext.rollback()
            throw error
        }
    }
}
