// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation
import SwiftData

public extension StorageService {
    /// Replaces the text of a text, code, link or color clip (ADR 0016). The text is sealed and judged as a copy is
    /// (blob and preview bound to the clip's id, a new content hash, the secret scan, the kind and language read
    /// again, a new search vector and signature); what the person did around it stays: title, note, tags, collection,
    /// pin, first copy and place in the history. An edit is not a use, so the clip does not move. The text may be one
    /// another clip already holds (ADR 0016). One Undo takes it back, and sync sends it as a change of the same clip.
    /// Rules that rewrite a copy are not applied: the person
    /// typed this. A secret is edited only once it is shown; that is the caller's rule.
    @discardableResult
    func updateText(id: UUID, text: String) throws -> TextEditOutcome {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return .empty }
        var descriptor = FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        guard let item = try modelContext.fetch(descriptor).first else { return .missing }
        let editable = TextEditOutcome.isEditable(type: item.type, analysisPending: item.analysisPending)
        guard item.blob != nil, editable else { return .notText }
        let payload = Data(text.utf8)
        let plainHash = payload.sha256Hex
        let key = try? encryption.loadOrCreateKey()
        let forms = ContentHash.candidates(for: plainHash, key: key)
        if forms.contains(item.contentHash) { return .unchanged }
        let before = ClipSnapshot(item: item, linkPreviewFile: linkPreviews.sealedFile(for: id))
        let syncClock = SyncJournal.isApplyingRemote ? nil : SyncJournal.clock(for: modelContainer)
        try replaceText(of: item, with: text, plainHash: plainHash, key: key) { edited in
            guard let syncClock else { return }
            let editStamp = syncClock.next()
            edited.updateMetadata {
                $0.textEditedClock = editStamp.encoded
                $0.textVersions = SyncVersionVector.incremented($0.textVersions ?? [:], for: syncClock.deviceID)
            }
            edited.stampEdit(editStamp)
        }
        if item.isPinned { try followSnippets(after: item) }
        recordReplacement(of: item, before: before, kind: .text)
        return .saved
    }

    /// `updateText` for a draft started at `revision` (ADR 0016): nothing is written when the clip's content changed
    /// since (sync, another window) or the clip is gone, so a change that arrived meanwhile is never overwritten
    /// unseen.
    /// The check, the write and the new revision are one turn of the actor.
    func updateText(id: UUID, text: String, ifStillAt revision: String) throws -> RevisedTextEdit {
        guard let current = try contentHash(ofClip: id) else { return .gone }
        guard TextEditPolicy.mayWrite(startedAt: revision, current: current) else { return .stale }
        let outcome = try updateText(id: id, text: text)
        return try .written(outcome, revision: contentHash(ofClip: id))
    }

    /// The clip's content hash as the store holds it now, or nil when the clip is gone: the revision a draft starts at.
    func contentHash(ofClip id: UUID) throws -> String? {
        var descriptor = FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first?.contentHash
    }
}

extension StorageService {
    /// Seals, judges and re-hashes a clip's new text and saves it, with whatever `beforeSave` changes in the same save.
    /// What this device keeps about the clip on its own (shortcut slot, fill-ins, paste days, capture method, source
    /// colour, place in the history) stays.
    func replaceText(
        of item: ClipboardItem, with text: String, plainHash: String, key: SymmetricKey?,
        mimeType arrivedMimeType: String? = nil, beforeSave: (ClipboardItem) throws -> Void = { _ in }
    ) throws {
        let payload = Data(text.utf8)
        let classified = Self.classifyEdit(text, of: item)
        if classified.type == .url, skipExplicitLinks() { try verifyLink(text) }
        let mimeType = arrivedMimeType ?? (classified.type == .url && item.blob?.mimeType == "public.url"
            ? "public.url" : "public.utf8-plain-text")
        if ClipSizePolicy.isTooLarge(byteCount: payload.count, typeIdentifier: mimeType) {
            throw ClipSizePolicy.TooLarge(message: ClipSizePolicy.message(
                byteCount: payload.count, typeIdentifier: mimeType
            ))
        }
        let id = item.id
        let wasLink = item.type == .url
        do {
            let contentHash = ContentHash.stored(plainHash, key: key)
            try StoreMutationGate.withWriteLock(for: modelContainer) {
                try sealText(payload, mimeType: mimeType, into: item)
                try applyEditedText(text, classified: classified, contentHash: contentHash, to: item)
                item.contentHash = contentHash
                if wasLink { forgetLinkPreview(of: item) }
                try beforeSave(item)
                StorageCachePurge.clearPlaintextMemos()
                try saveOrRollback()
            }
        } catch {
            modelContext.rollback()
            throw error
        }
        if wasLink { linkPreviews.delete(ids: [id]) }
        similarity.remove(id)
        lastItemStore.clear(ifItemID: id)
        mirrorIfNewest(item)
        startEmbedding(for: item, text: text)
        noteSignature(of: item, text: text)
    }

    /// A pinned clip that gained its first placeholder brings the Snippets collection; the last snippet losing its own
    /// lets it go (ADR 0016).
    private func followSnippets(after item: ClipboardItem) throws {
        if item.isTemplate {
            try ensureSnippetsCollection()
        } else {
            try pruneEmptySnippetsCollectionIfNeeded()
            if modelContext.hasChanges { try saveOrRollback() }
        }
    }

    /// A snippet stays a text snippet whatever its text reads as (ADR 0016): a template is not a link to open or a
    /// color to show, and only text and code are listed as snippets.
    static func classifyEdit(_ text: String, of item: ClipboardItem) -> ContentClassifier.Result {
        let classified = ContentClassifier.classify(text: text)
        guard item.isPinned, text.contains("{{"), classified.type != .text, classified.type != .code else {
            return classified
        }
        return ContentClassifier.Result(type: .text)
    }

    /// Seals `payload` as the clip's blob under its own id, dropping any rich text from the copy it replaces.
    func sealText(_ payload: Data, mimeType: String, into item: ClipboardItem) throws {
        let envelope = try encryption.encrypt(
            payload, associatedData: BlobEncryption.associatedData(itemID: item.id, field: .blob)
        )
        let blob = item.blob ?? ClipboardBlob(
            encryptedData: envelope.ciphertext, nonceData: envelope.nonce, mimeType: mimeType
        )
        blob.encryptedData = envelope.ciphertext
        blob.nonceData = envelope.nonce
        blob.mimeType = mimeType
        blob.encryptedRichData = nil
        blob.richNonceData = nil
        blob.aadBound = true
        if item.blob == nil {
            item.blob = blob
            modelContext.insert(blob)
        }
    }

    /// A kept password-manager copy (ADR 0004) and a text the person hid with Treat as Secret (ADR 0003) stay hidden
    /// whatever they are changed to; anything else is scanned again, with what the person taught, so a secret added is
    /// masked and a secret removed is shown.
    private func applyEditedText(
        _ text: String, classified: ContentClassifier.Result, contentHash: String, to item: ClipboardItem
    ) throws {
        let keepsHidden = item.isKeptConcealedCopy
            || item.sensitivityRaw == SensitivityCategory.markedSecret.rawValue
        let learned = learnedRules.applied()
        item.typeRaw = classified.type.rawValue
        item.detectedLanguage = classified.type == .code || classified.type == .text
            ? classified.detectedLanguage : nil
        item.byteSize = text.utf8.count
        item.textLength = classified.type == .text || classified.type == .code ? text.count : 0
        item.embeddingData = nil
        item.updateMetadata {
            $0.signature = nil
            $0.entityHint = nil
        }
        item.isNSFW = item.isAlwaysCovered
            || (classified.type == .url && LearnedSensitivityJudge.isExplicitLink(text, rules: learned))
        if keepsHidden { return }
        let sensitivity = LearnedSensitivityJudge.secret(in: text, contentHash: contentHash, rules: learned)
        let preview = sensitivity?.maskedPreview ?? String(text.prefix(500))
        let sealed = try storedPreview(
            for: item.id, clipType: classified.type, sensitivity: sensitivity, preview: preview
        )
        item.sensitivityRaw = sensitivity?.category.rawValue
        item.legacySensitivityMaskedPreview = sealed.envelope == nil ? sensitivity?.maskedPreview : nil
        item.previewText = sealed.plain
        item.previewCiphertext = sealed.envelope?.ciphertext
        item.previewNonce = sealed.envelope?.nonce
        item.previewAADBound = sealed.envelope != nil
        if classified.type == .text, sensitivity == nil, !item.isAlwaysCovered,
           let hint = CardEntityHintExtractor.extract(from: text)
        {
            item.updateMetadata { $0.entityHint = hint }
        }
    }

    private func forgetLinkPreview(of item: ClipboardItem) {
        item.ogImageThumbnail = nil
        item.updateMetadata {
            $0.ogTitle = nil
            $0.ogSiteName = nil
            $0.linkPreviewFetched = nil
            $0.linkPreviewVersion = nil
        }
    }

    func mirrorIfNewest(_ item: ClipboardItem) {
        var newest = FetchDescriptor<ClipboardItem>(sortBy: [SortDescriptor(\.timestamp, order: .reverse)])
        newest.fetchLimit = 1
        guard (try? modelContext.fetch(newest).first)?.id == item.id else { return }
        mirrorToLastItemFile(item)
    }
}
