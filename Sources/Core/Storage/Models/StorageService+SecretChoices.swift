// SPDX-License-Identifier: MIT
import Foundation
import SwiftData

/// Treat as Secret and Not a Secret (ADR 0090). Each is one Undo step, carries the clip's stored content (never
/// plaintext) and what it taught, and is undone by forgetting that lesson. The text itself is not changed, so the
/// content hash, and every rule keyed by it, stays.
public extension StorageService {
    /// Hides a text or code clip with the whole preview masked, and teaches that this exact text is a secret.
    func treatAsSecret(id: UUID) throws -> SecretChoiceOutcome {
        guard let item = try choosableClip(id: id) else { return .missing }
        guard SecretChoice.offered(for: item) != nil, item.blob != nil else { return .notText }
        guard item.sensitivityRaw == nil else { return .unchanged }
        let before = ClipSnapshot(item: item, linkPreviewFile: nil)
        let mask = SensitiveContentDetector.markedSecret
        do {
            try applySensitivity(mask, preview: mask.maskedPreview, to: item)
            item.embeddingData = nil
            item.updateMetadata { $0.signature = nil }
            PreviewTextCache.shared.clear()
            try saveOrRollback()
        } catch {
            modelContext.rollback()
            throw error
        }
        similarity.remove(id)
        lastItemStore.clear(ifItemID: id)
        mirrorIfNewest(item)
        let change = learnedRules.learns ? LearnedSensitivityJudge.change(
            hidingTextWithHash: item.contentHash, rules: learnedRules.all(), at: clock(),
            sourceAppName: item.sourceAppName
        ) : .none
        recordSecretChoice(of: item, before: before, change: change, hidden: true)
        return .saved
    }

    /// Shows a clip the scan's heuristics masked (or the person hid), and teaches the heuristics to skip this exact
    /// text. Refused when an exact matcher still finds a secret in it: those are never relaxed.
    func showAsNotSecret(id: UUID) throws -> SecretChoiceOutcome {
        guard let item = try choosableClip(id: id) else { return .missing }
        guard item.sensitivityRaw != nil else { return .unchanged }
        guard SecretChoice.offered(for: item) == .notASecret else { return .stillSecret }
        guard let text = item.blob?.decryptedText() else { return .notText }
        if SensitiveContentDetector.detect(in: text, relaxingHeuristics: true) != nil { return .stillSecret }
        let heuristicsFlagIt = SensitiveContentDetector.detect(in: text) != nil
        let before = ClipSnapshot(item: item, linkPreviewFile: nil)
        do {
            try applySensitivity(nil, preview: String(text.prefix(500)), to: item)
            PreviewTextCache.shared.clear()
            try saveOrRollback()
        } catch {
            modelContext.rollback()
            throw error
        }
        lastItemStore.clear(ifItemID: id)
        mirrorIfNewest(item)
        startEmbedding(for: item, text: text)
        noteSignature(of: item, text: text)
        let change = learnedRules.learns ? LearnedSensitivityJudge.change(
            showingTextWithHash: item.contentHash, heuristicsFlagIt: heuristicsFlagIt, rules: learnedRules.all(),
            at: clock(), sourceAppName: item.sourceAppName
        ) : .none
        recordSecretChoice(of: item, before: before, change: change, hidden: false)
        return .saved
    }
}

extension StorageService {
    /// Sets a clip's sensitivity and its stored preview together: a mask in the clear, anything else sealed.
    func applySensitivity(
        _ sensitivity: SensitiveContentDetector.Result?, preview: String, to item: ClipboardItem
    ) throws {
        let sealed = try storedPreview(for: item.id, clipType: item.type, sensitivity: sensitivity, preview: preview)
        item.sensitivityRaw = sensitivity?.category.rawValue
        item.sensitivityMaskedPreview = sensitivity?.maskedPreview
        item.previewText = sealed.plain
        item.previewCiphertext = sealed.envelope?.ciphertext
        item.previewNonce = sealed.envelope?.nonce
        item.previewAADBound = sealed.envelope != nil
    }

    /// The rule is learned only once the clip is saved, and only what was learned is kept for Undo to forget.
    private func recordSecretChoice(
        of item: ClipboardItem, before: ClipSnapshot, change: LearnedRuleChange, hidden: Bool
    ) {
        let learned = learnedRules.apply(change) ? change : .none
        let after = ClipSnapshot(item: item, linkPreviewFile: nil)
        guard before.isHoldable, after.isHoldable else { return }
        undoHistory.record(UndoEntry(.secretChosen(
            [ClipReplacement(before: before, after: after)], learned, hidden: hidden
        )))
    }

    private func choosableClip(id: UUID) throws -> ClipboardItem? {
        var descriptor = FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }
}
