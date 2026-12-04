// SPDX-License-Identifier: MIT
import Foundation
import SwiftData

/// Treat as Secret and Not a Secret (ADR 0090). Each is one Undo step, carries the clip's stored content (never
/// plaintext) and what it taught, and is undone by forgetting that lesson. The text itself is not changed, so the
/// content hash, and every rule keyed by it, stays.
public extension StorageService {
    /// Hides a text or code clip with the whole preview masked, and teaches that this exact text is a secret. Every
    /// other clip that holds the same text (ADR 0053) is hidden with it, in the same Undo step.
    @discardableResult
    func treatAsSecret(id: UUID) throws -> SecretChoiceOutcome {
        guard let item = try choosableClip(id: id) else { return .missing }
        guard SecretChoice.offered(for: item) != nil, item.blob != nil else { return .notText }
        guard item.sensitivityRaw == nil else { return .unchanged }
        let clips = try [item] + twins(of: item) { SecretChoice.offered(for: $0) == .treatAsSecret }
        try hideAsSecrets(clips, teachingFrom: [item])
        return .saved
    }

    /// Treat as Secret on a selection: every unmasked text or code clip in it, and their twins, hidden and taught in
    /// one save and one Undo step. A clip already hidden, not a text or gone is left alone. Returns how many of the
    /// given clips were hidden.
    @discardableResult
    func treatAsSecret(ids: [UUID]) throws -> Int {
        var teachers: [ClipboardItem] = []
        var clips: [ClipboardItem] = []
        var taken = Set<UUID>()
        for id in ids {
            guard !taken.contains(id), let item = try choosableClip(id: id),
                  SecretChoice.offered(for: item) == .treatAsSecret, item.blob != nil else { continue }
            teachers.append(item)
            let holders = try [item] + twins(of: item) { SecretChoice.offered(for: $0) == .treatAsSecret }
            for clip in holders where taken.insert(clip.id).inserted {
                clips.append(clip)
            }
        }
        guard !clips.isEmpty else { return 0 }
        try hideAsSecrets(clips, teachingFrom: teachers)
        return Set(ids).intersection(taken).count
    }

    private func hideAsSecrets(_ clips: [ClipboardItem], teachingFrom teachers: [ClipboardItem]) throws {
        let before = clips.map { ClipSnapshot(item: $0, linkPreviewFile: nil) }
        let mask = SensitiveContentDetector.markedSecret
        do {
            for clip in clips {
                try applySensitivity(mask, preview: mask.maskedPreview, to: clip)
                clip.embeddingData = nil
                clip.updateMetadata {
                    $0.signature = nil
                    $0.shownByChoice = nil
                }
            }
            PreviewTextCache.shared.clear()
            try saveOrRollback()
        } catch {
            modelContext.rollback()
            throw error
        }
        for clip in clips {
            similarity.remove(clip.id)
            lastItemStore.clear(ifItemID: clip.id)
            mirrorIfNewest(clip)
        }
        let rules = learnedRules.all()
        let change = learnedRules.learns ? teachers.reduce(LearnedRuleChange.none) { taught, item in
            taught.merging(LearnedSensitivityJudge.change(
                hidingTextWithHash: item.contentHash, rules: rules, at: clock(), sourceAppName: item.sourceAppName
            ))
        } : .none
        recordSecretChoice(of: clips, before: before, change: change, hidden: true)
    }

    /// Shows a clip the scan's heuristics masked (or the person hid), and teaches the heuristics to skip this exact
    /// text; every other clip holding it that was hidden the same way is shown with it. Refused when an exact matcher
    /// still finds a secret in it: those are never relaxed.
    @discardableResult
    func showAsNotSecret(id: UUID) throws -> SecretChoiceOutcome {
        guard let item = try choosableClip(id: id) else { return .missing }
        if let refusal = try notASecretRefusal(for: item) { return refusal }
        guard let text = item.blob?.decryptedText() else { return .notText }
        let heuristicsFlagIt = SensitiveContentDetector.detect(in: text) != nil
        let clips = try [item] + twins(of: item) { SecretChoice.offered(for: $0) == .notASecret }
        let before = clips.map { ClipSnapshot(item: $0, linkPreviewFile: nil) }
        do {
            for clip in clips {
                try applySensitivity(nil, preview: String(text.prefix(500)), to: clip)
                clip.updateMetadata { $0.shownByChoice = true }
            }
            PreviewTextCache.shared.clear()
            try saveOrRollback()
        } catch {
            modelContext.rollback()
            throw error
        }
        for clip in clips {
            lastItemStore.clear(ifItemID: clip.id)
            mirrorIfNewest(clip)
            startEmbedding(for: clip, text: text)
            noteSignature(of: clip, text: text)
        }
        let change = learnedRules.learns ? LearnedSensitivityJudge.change(
            showingTextWithHash: item.contentHash, heuristicsFlagIt: heuristicsFlagIt, rules: learnedRules.all(),
            at: clock(), sourceAppName: item.sourceAppName
        ) : .none
        recordSecretChoice(of: clips, before: before, change: change, hidden: false)
        return .saved
    }

    /// Why Not a Secret would be refused, asked before Touch ID so the person is not asked for nothing: nil when the
    /// clip can be shown.
    func notASecretRefusal(id: UUID) throws -> SecretChoiceOutcome? {
        guard let item = try choosableClip(id: id) else { return .missing }
        return try notASecretRefusal(for: item)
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

    /// The rule is learned only once the clips are saved, and only what was learned is kept for Undo to forget.
    private func recordSecretChoice(
        of clips: [ClipboardItem], before: [ClipSnapshot], change: LearnedRuleChange, hidden: Bool
    ) {
        let learned = learnedRules.apply(change) ? change : .none
        let after = clips.map { ClipSnapshot(item: $0, linkPreviewFile: nil) }
        guard (before + after).allSatisfy(\.isHoldable) else { return }
        undoHistory.record(UndoEntry(.secretChosen(
            zip(before, after).map { ClipReplacement(before: $0, after: $1) }, learned, hidden: hidden
        )))
    }

    private func notASecretRefusal(for item: ClipboardItem) throws -> SecretChoiceOutcome? {
        guard item.sensitivityRaw != nil else { return .unchanged }
        guard SecretChoice.offered(for: item) == .notASecret else { return .stillSecret }
        guard let text = item.blob?.decryptedText() else { return .notText }
        return SensitiveContentDetector.detect(in: text, relaxingHeuristics: true) == nil ? nil : .stillSecret
    }

    /// The other clips that hold this clip's text (ADR 0053) and are in the state the choice changes.
    private func twins(
        of item: ClipboardItem, where qualifies: (ClipboardItem) -> Bool
    ) throws
    -> [ClipboardItem] {
        let id = item.id
        return try modelContext.fetch(Self.holding([item.contentHash]))
            .filter { $0.id != id && $0.blob != nil && qualifies($0) }
    }

    private func choosableClip(id: UUID) throws -> ClipboardItem? {
        var descriptor = FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }
}
