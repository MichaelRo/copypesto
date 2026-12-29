// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation
import SwiftData

public enum AssignFreeSlotResult: Equatable, Sendable {
    case assigned
    case slotTaken
    case clipGone
}

public extension StorageService {
    /// Saves text as a snippet: it goes through `ingest` like any copy (sealed preview and blob, sensitivity masking,
    /// searchable, part of every backup) and is then pinned. Text the history already holds is pinned in place instead
    /// of becoming a second clip. Returns nil when ingest kept nothing.
    @discardableResult
    func addSnippet(_ text: String, title: String? = nil) async throws -> UUID? {
        guard let added = try await insertSnippet(text, title: title, recordsEdit: true) else { return nil }
        if added.created { undoHistory.record(UndoEntry(.clipsAdded(AddedClips(kind: .snippet, ids: [added.id])))) }
        return added.id
    }

    /// Saves several snippets as one action, which one Undo takes back. Returns how many were kept.
    func addSnippets(_ snippets: [(text: String, title: String?)]) async -> Int {
        var kept = 0
        var created: [UUID] = []
        for snippet in snippets {
            guard let added = try? await insertSnippet(snippet.text, title: snippet.title, recordsEdit: false) else {
                continue
            }
            kept += 1
            if added.created { created.append(added.id) }
        }
        if UndoPolicy.canHold(clipCount: created.count) {
            undoHistory.record(UndoEntry(.clipsAdded(AddedClips(kind: .snippet, ids: created))))
        }
        return kept
    }

    private func insertSnippet(
        _ text: String, title: String?, recordsEdit: Bool
    ) async throws
    -> (id: UUID, created: Bool)? {
        let payload = Data(text.utf8)
        let hash = payload.sha256Hex
        let forms = ContentHash.candidates(for: hash, key: try? encryption.loadOrCreateKey())
        let descriptor = Self.holding(forms)
        let before = try modelContext.fetch(descriptor).first.map(ClipFieldState.init)
        try await ingest(PasteboardCapture(
            typeIdentifier: "public.utf8-plain-text", payload: payload, payloadString: text, contentHash: hash
        ))
        guard let item = try modelContext.fetch(descriptor).first else { return nil }
        item.isPinned = true
        item.blob?.encryptedRichData = nil
        item.blob?.richNonceData = nil
        if let title, item.customTitle == nil { item.customTitle = title }
        StorageCachePurge.clearPlaintextMemos()
        try ensureSnippetsCollection()
        try saveOrRollback()
        if let before, recordsEdit { recordEdits([(item, before)]) }
        return (item.id, before == nil)
    }

    /// Makes a text or code clip a snippet in place (ADR 0016): the same clip takes the new text and is pinned, so its
    /// note, tags, collection and place stay, and one Undo takes back both the text and the pin. The text must hold a
    /// `{{placeholder}}` (`ClipboardItem.isTemplate`); a caller turns `{name}` into fill-ins first. A secret, a clip
    /// still being judged or one that is not text is refused. Throws `ClipSizePolicy.TooLarge` for a text over the
    /// limit.
    @discardableResult
    func convertToSnippet(id: UUID, title: String?, text: String) throws -> SnippetConversion {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, text.contains("{{") else {
            return .needsPlaceholder
        }
        guard let item = try clip(id: id) else { return .missing }
        guard item.type == .text || item.type == .code, !item.analysisPending, item.sensitivityRaw == nil,
              item.blob != nil else { return .notConvertible }
        let before = ClipSnapshot(item: item, linkPreviewFile: nil)
        try writeSnippet(text, title: title, to: item, pinning: true)
        recordReplacement(of: item, before: before, kind: .made)
        return .converted
    }

    /// `convertToSnippet` for a window that showed the clip at `revision` (ADR 0016): nothing is written when the
    /// clip's content changed since or the clip is gone. The check, the write and the new revision are one turn of
    /// the actor.
    func convertToSnippet(
        id: UUID, title: String?, text: String, ifStillAt revision: String
    ) throws
    -> RevisedSnippetConversion {
        guard let current = try contentHash(ofClip: id) else { return .gone }
        guard current == revision else { return .stale }
        let outcome = try convertToSnippet(id: id, title: title, text: text)
        guard outcome == .converted else { return .refused(outcome) }
        return try .converted(revision: contentHash(ofClip: id))
    }

    private func clip(id: UUID) throws -> ClipboardItem? {
        var descriptor = FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }

    private func writeSnippet(_ text: String, title: String?, to item: ClipboardItem, pinning: Bool = false) throws {
        let payload = Data(text.utf8)
        let typeIdentifier = "public.utf8-plain-text"
        if ClipSizePolicy.isTooLarge(byteCount: payload.count, typeIdentifier: typeIdentifier) {
            throw ClipSizePolicy.TooLarge(message: ClipSizePolicy.message(
                byteCount: payload.count, typeIdentifier: typeIdentifier
            ))
        }
        try sealText(payload, mimeType: typeIdentifier, into: item)
        try applySnippetText(text, payload: payload, to: item)
        item.updateMetadata { $0.signature = nil }
        similarity.remove(item.id)
        let trimmedTitle = title?.trimmingCharacters(in: .whitespacesAndNewlines)
        item.customTitle = trimmedTitle?.isEmpty == false ? trimmedTitle : nil
        if pinning { item.isPinned = true }
        if !SyncJournal.isApplyingRemote, let syncClock = SyncJournal.clock(for: modelContainer) {
            let editStamp = syncClock.next()
            item.updateMetadata {
                $0.textEditedClock = editStamp.encoded
                $0.textVersions = SyncVersionVector.incremented($0.textVersions ?? [:], for: syncClock.deviceID)
            }
            item.stampEdit(editStamp)
        }
        StorageCachePurge.clearPlaintextMemos()
        try ensureSnippetsCollection()
        try saveOrRollback()
        lastItemStore.clear(ifItemID: item.id)
    }

    private func applySnippetText(_ text: String, payload: Data, to item: ClipboardItem) throws {
        let classified = ContentClassifier.classify(text: text)
        let contentHash = ContentHash.stored(payload.sha256Hex, key: try? encryption.loadOrCreateKey())
        let keepsHidden = item.isKeptConcealedCopy
            || item.sensitivityRaw == SensitivityCategory.markedSecret.rawValue
        item.typeRaw = (classified.type == .code ? ClipboardType.code : .text).rawValue
        item.detectedLanguage = classified.type == .code || classified.type == .text ? classified.detectedLanguage : nil
        item.byteSize = payload.count
        item.textLength = text.count
        item.embeddingData = nil
        item.contentHash = contentHash
        if keepsHidden { return }
        let sensitivity = LearnedSensitivityJudge.secret(
            in: text, contentHash: contentHash, rules: learnedRules.applied()
        )
        let preview = sensitivity?.maskedPreview ?? String(text.prefix(500))
        let sealed = try storedPreview(
            for: item.id, clipType: classified.type == .code ? .code : .text,
            sensitivity: sensitivity, preview: preview
        )
        item.sensitivityRaw = sensitivity?.category.rawValue
        item.legacySensitivityMaskedPreview = sealed.envelope == nil ? sensitivity?.maskedPreview : nil
        item.previewText = sealed.plain
        item.previewCiphertext = sealed.envelope?.ciphertext
        item.previewNonce = sealed.envelope?.nonce
        item.previewAADBound = sealed.envelope != nil
    }

    /// Pins the clip if it is not pinned and unpins it if it is. A shortcut only works for a pinned clip, so unpinning
    /// frees it. Returns the new state, or nil when no such clip exists.
    @discardableResult
    func togglePinned(id: UUID) throws -> Bool? {
        var descriptor = FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        guard let item = try modelContext.fetch(descriptor).first else { return nil }
        let before = ClipFieldState(item)
        item.isPinned.toggle()
        if !item.isPinned {
            item.setShortcut(nil)
            try pruneEmptySnippetsCollectionIfNeeded()
        } else {
            try ensureSnippetsCollection()
        }
        try saveOrRollback()
        recordEdits([(item, before)])
        return item.isPinned
    }

    /// Sets `isPinned` across several clips in one undoable batch.
    func setPinned(ids: [UUID], pinned: Bool) throws {
        guard !ids.isEmpty else { return }
        let wanted = Set(ids)
        let all = try modelContext.fetch(FetchDescriptor<ClipboardItem>())
        var edits: [(ClipboardItem, ClipFieldState)] = []
        for item in all where wanted.contains(item.id) && item.isPinned != pinned {
            edits.append((item, ClipFieldState(item)))
            item.isPinned = pinned
            if !pinned { item.setShortcut(nil) }
        }
        guard !edits.isEmpty else { return }
        if !pinned {
            try pruneEmptySnippetsCollectionIfNeeded()
        } else {
            try ensureSnippetsCollection()
        }
        try saveOrRollback()
        recordEdits(edits)
    }

    /// Ensures the smart `Snippets` collection exists when at least one snippet is configured and the user has not
    /// explicitly deleted the `Snippets` collection.
    func ensureSnippetsCollection() throws {
        let pinned = try modelContext.fetch(FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.isPinned }))
        guard pinned.contains(where: \.isTemplate) else { return }
        let targetID = PredicateRuleSet.snippetsCollectionID
        let tombstones = try modelContext.fetchCount(FetchDescriptor<DeletedItemTombstone>(
            predicate: #Predicate { $0.id == targetID }
        ))
        guard tombstones == 0 else { return }
        let existing = try modelContext.fetch(FetchDescriptor<Pinboard>())
        guard !existing.contains(where: { $0.id == targetID || Self.isSnippetsSmartCollection($0) }) else { return }
        try insertSnippetsSmartCollection(targetID: targetID, existing: existing)
        if modelContext.hasChanges {
            try saveOrRollback()
        }
    }

    /// Restores the smart `Snippets` collection even if the user previously deleted it (clearing its tombstone).
    func restoreSnippetsCollection() throws {
        let targetID = PredicateRuleSet.snippetsCollectionID
        let tombstones = try modelContext.fetch(FetchDescriptor<DeletedItemTombstone>(
            predicate: #Predicate { $0.id == targetID }
        ))
        for tombstone in tombstones {
            modelContext.delete(tombstone)
        }
        let existing = try modelContext.fetch(FetchDescriptor<Pinboard>())
        if !existing.contains(where: { $0.id == targetID || Self.isSnippetsSmartCollection($0) }) {
            try insertSnippetsSmartCollection(targetID: targetID, existing: existing)
        }
        if modelContext.hasChanges {
            try saveOrRollback()
        }
    }

    private func insertSnippetsSmartCollection(targetID: UUID, existing: [Pinboard]) throws {
        let nextOrder = (existing.map(\.sortOrder).max() ?? -1) + 1
        let data = try SmartCollectionPredicate.encodeRuleSet(PredicateRuleSet.snippets)
        let board = Pinboard(
            id: targetID,
            name: CollectionNaming.uniqueName(FirstRunSamples.collectionName, existing: existing.map(\.name)),
            symbolName: "curlybraces",
            colorHex: "#2F8B4C",
            sortOrder: nextOrder,
            isSmart: true,
            smartPredicateData: data
        )
        modelContext.insert(board)
    }

    /// Removes the auto-created `Snippets` smart collection (without recording a deletion tombstone) when no snippets
    /// remain, provided the user has not renamed or edited its rule.
    func pruneEmptySnippetsCollectionIfNeeded() throws {
        let pinned = try modelContext.fetch(FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.isPinned }))
        guard !pinned.contains(where: \.isTemplate) else { return }
        let targetID = PredicateRuleSet.snippetsCollectionID
        guard let board = try modelContext.fetch(FetchDescriptor<Pinboard>(
            predicate: #Predicate { $0.id == targetID }
        )).first else { return }
        guard board.name == FirstRunSamples.collectionName, Self.isSnippetsSmartCollection(board) else { return }
        modelContext.delete(board)
    }

    static func isSnippetsSmartCollection(_ board: Pinboard) -> Bool {
        board.isSnippetsSmartCollection
    }

    /// Gives the clip the shortcut ⌃`slot` (1 to 9), or takes its shortcut away with nil. The shortcut belongs to one
    /// clip, so another clip that held it loses it, and a clip given one is pinned. Returns false for a slot that does
    /// not exist or a clip that is not there.
    @discardableResult
    func assignHotkeySlot(_ slot: Int?, to id: UUID) throws -> Bool {
        if let slot, !(1...9).contains(slot) { return false }
        var descriptor = FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        guard let item = try modelContext.fetch(descriptor).first else { return false }
        var before = [(item: item, state: ClipFieldState(item))]
        if let slot {
            let holders = try modelContext.fetch(FetchDescriptor<ClipboardItem>(
                predicate: #Predicate { $0.pinnedHotkeyIndex == slot }
            ))
            for other in holders where other.id != id {
                before.append((other, ClipFieldState(other)))
                other.setShortcut(nil)
            }
            item.isPinned = true
        }
        item.setShortcut(slot)
        try saveOrRollback()
        recordEdits(before)
        return true
    }

    /// Assigns a shortcut slot to a clip only if the slot is currently free.
    @discardableResult
    func assignFreeHotkeySlot(_ slot: Int, to id: UUID) throws -> AssignFreeSlotResult {
        guard (1...9).contains(slot) else { return .slotTaken }
        var descriptor = FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        guard let item = try modelContext.fetch(descriptor).first else { return .clipGone }

        let holders = try modelContext.fetch(FetchDescriptor<ClipboardItem>(
            predicate: #Predicate { $0.pinnedHotkeyIndex == slot }
        ))
        if holders.contains(where: { $0.id != id }) {
            return .slotTaken
        }

        let before = [(item: item, state: ClipFieldState(item))]
        item.isPinned = true
        item.setShortcut(slot)
        try saveOrRollback()
        recordEdits(before)
        return .assigned
    }

    /// Snippets saved before they went through `ingest` have no blob, so they paste only their first 500 characters
    /// and are left out of backups. This gives each one a blob from the text it still has and seals its preview.
    /// Idempotent. Clips that hold a secret are left alone: their stored text is a mask.
    @discardableResult
    func giveSnippetsABlob() async throws -> Int {
        let textRaw = ClipboardType.text.rawValue
        var changed = 0
        try await forEachClip(matching: FetchDescriptor<ClipboardItem>(
            predicate: #Predicate { $0.isPinned && $0.blob == nil && $0.typeRaw == textRaw }
        )) { item in
            guard item.sensitivityRaw == nil else { return }
            let text = item.displayPreviewText
            guard !text.isEmpty else { return }
            let payload = Data(text.utf8)
            let envelope = try encryption.encrypt(
                payload, associatedData: BlobEncryption.associatedData(itemID: item.id, field: .blob)
            )
            let blob = ClipboardBlob(
                encryptedData: envelope.ciphertext, nonceData: envelope.nonce, mimeType: "public.utf8-plain-text"
            )
            blob.aadBound = true
            item.blob = blob
            modelContext.insert(blob)
            if item.previewCiphertext == nil {
                let preview = try encryption.encrypt(
                    payload, associatedData: BlobEncryption.associatedData(itemID: item.id, field: .preview)
                )
                item.previewCiphertext = preview.ciphertext
                item.previewNonce = preview.nonce
                item.previewAADBound = true
                item.previewText = ""
            }
            changed += 1
        }
        return changed
    }
}
