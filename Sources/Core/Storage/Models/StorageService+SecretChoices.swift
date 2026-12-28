// SPDX-License-Identifier: MIT
import Foundation
import SwiftData

/// Treat as Secret and Not a Secret (ADR 0003). Each is one Undo step, carries the clip's stored content (never
/// plaintext) and what it taught, and is undone by forgetting that lesson. The text itself is not changed, so the
/// content hash, and every rule keyed by it, stays.
public extension StorageService {
    /// Hides a text, code, or picture clip with its preview masked, and teaches that this exact content is a secret.
    /// Every other clip that holds the same content (ADR 0016) is hidden with it, in the same Undo step.
    @discardableResult
    func treatAsSecret(id: UUID) throws -> SecretChoiceOutcome {
        guard let item = try choosableClip(id: id) else { return .missing }
        guard SecretChoice.offered(for: item) != nil, item.blob != nil else { return .notText }
        guard item.sensitivityRaw == nil else { return .unchanged }
        let clips = try [item] + twins(of: item) { SecretChoice.offered(for: $0) == .treatAsSecret }
        try hideAsSecrets(clips, teachingFrom: [item])
        return .saved
    }

    /// Treat as Secret on a selection: every unmasked text, code, or picture clip in it, and their twins, hidden and
    /// taught in one save and one Undo step. A clip already hidden, unsupported, or gone is left alone. Returns how
    /// many of the given clips were hidden.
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
                    $0.pendingGIFSourceURL = nil
                    $0.entityHint = nil
                }
            }
            StorageCachePurge.clearPlaintextMemos()
            try saveOrRollback()
        } catch {
            modelContext.rollback()
            throw error
        }
        for clip in clips {
            recognizedTexts.delete(ids: [clip.id])
            ThumbnailService.invalidate(id: clip.id)
            BarcodeDetector.invalidate(id: clip.id)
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

    /// Shows a hidden clip (and its exact twins). Heuristic and user-marked clips unmask directly and may teach a local
    /// rule; hard-matcher detections require `confirmedHardMatch: true`, unmask only these clips via `shownByChoice`,
    /// and never teach a global relaxation rule (ADR 0003).
    @discardableResult
    func showAsNotSecret(id: UUID, confirmedHardMatch: Bool = false) throws -> SecretChoiceOutcome {
        guard let item = try choosableClip(id: id) else { return .missing }
        let policy = try notASecretPolicy(for: item)
        let isHardMatch: Bool
        switch policy {
        case .allow:
            isHardMatch = false
        case .confirmHardMatch:
            guard confirmedHardMatch else { return .stillSecret }
            isHardMatch = true
        case let .refuse(outcome):
            return outcome
        }
        let text = item.type == .image ? nil : item.blob?.decryptedText()
        if item.type != .image, text == nil { return .notText }
        let heuristicsFlagIt = text.map { SensitiveContentDetector.detect(in: $0) != nil } ?? false
        let clips = try [item] + qualifyingNotASecretTwins(of: item, confirmedHardMatch: confirmedHardMatch)
        let before = clips.map { ClipSnapshot(item: $0, linkPreviewFile: nil) }
        do {
            let preview = text.map { String($0.prefix(500)) } ?? ""
            for clip in clips {
                try applySensitivity(nil, preview: preview, to: clip)
                clip.updateMetadata { $0.shownByChoice = true }
            }
            StorageCachePurge.clearPlaintextMemos()
            try saveOrRollback()
        } catch {
            modelContext.rollback()
            throw error
        }
        for clip in clips {
            if clip.type == .image { ThumbnailService.invalidate(id: clip.id) }
            lastItemStore.clear(ifItemID: clip.id)
            mirrorIfNewest(clip)
            if let text {
                startEmbedding(for: clip, text: text)
                noteSignature(of: clip, text: text)
            }
        }
        let change: LearnedRuleChange = if !isHardMatch, learnedRules.learns {
            LearnedSensitivityJudge.change(
                showingTextWithHash: item.contentHash, heuristicsFlagIt: heuristicsFlagIt, rules: learnedRules.all(),
                at: clock(), sourceAppName: item.sourceAppName
            )
        } else {
            .none
        }
        recordSecretChoice(of: clips, before: before, change: change, hidden: false)
        return .saved
    }

    /// What Not a Secret requires for this clip, asked before confirmation or Touch ID.
    func notASecretPolicy(id: UUID) throws -> SecretChoice.NotASecretPolicy {
        guard let item = try choosableClip(id: id) else { return .refuse(.missing) }
        return try notASecretPolicy(for: item)
    }

    /// Why Not a Secret would be refused without hard-match confirmation; nil when it can be shown directly.
    func notASecretRefusal(id: UUID) throws -> SecretChoiceOutcome? {
        switch try notASecretPolicy(id: id) {
        case .allow: nil
        case .confirmHardMatch: .stillSecret
        case let .refuse(outcome): outcome
        }
    }
}

extension StorageService {
    /// Sets a clip's sensitivity and seals its preview (masked preview for a secret, normal preview otherwise).
    func applySensitivity(
        _ sensitivity: SensitiveContentDetector.Result?, preview: String, to item: ClipboardItem
    ) throws {
        let sealed = try storedPreview(for: item.id, clipType: item.type, sensitivity: sensitivity, preview: preview)
        item.sensitivityRaw = sensitivity?.category.rawValue
        item.legacySensitivityMaskedPreview = sealed.envelope == nil ? sensitivity?.maskedPreview : nil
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

    private func notASecretPolicy(for item: ClipboardItem) throws -> SecretChoice.NotASecretPolicy {
        guard item.sensitivityRaw != nil else { return .refuse(.unchanged) }
        guard SecretChoice.offered(for: item) == .notASecret else { return .refuse(.stillSecret) }
        if item.type == .image {
            return item.sensitivity?.requiresOverrideConfirmation == true ? .confirmHardMatch : .allow
        }
        guard let text = item.blob?.decryptedText() else { return .refuse(.notText) }
        let hardMatch = item.sensitivity?.requiresOverrideConfirmation == true
            || SensitiveContentDetector.detect(in: text, relaxingHeuristics: true) != nil
        return hardMatch ? .confirmHardMatch : .allow
    }

    private func qualifyingNotASecretTwins(
        of item: ClipboardItem, confirmedHardMatch: Bool
    ) throws
    -> [ClipboardItem] {
        try twins(of: item) { twin in
            guard SecretChoice.offered(for: twin) == .notASecret else { return false }
            return confirmedHardMatch || (try? notASecretPolicy(for: twin)) != .confirmHardMatch
        }
    }

    /// The other clips that hold this clip's text (ADR 0016) and are in the state the choice changes.
    private func twins(
        of item: ClipboardItem, where qualifies: (ClipboardItem) -> Bool
    ) throws
    -> [ClipboardItem] {
        let id = item.id
        return try modelContext.fetch(Self.holding([item.contentHash]))
            .filter { $0.id != id && $0.blob != nil && qualifies($0) }
    }

    /// Retroactively covers existing link clips (and deferred-GIF stills) from a newly added site rule (UX 26, ADR
    /// 0003). Marks matching clips as `isNSFW = true` and `alwaysCovered = true`, returning how many clips were newly
    /// covered.
    @discardableResult
    public func coverExistingClips(matchingSite typed: String) throws -> [UUID] {
        guard let siteKey = LearnedSensitivityJudge.siteKey(from: typed) else { return [] }
        let urlRaw = ClipboardType.url.rawValue
        let imageRaw = ClipboardType.image.rawValue
        let descriptor = FetchDescriptor<ClipboardItem>(predicate: #Predicate {
            $0.sensitivityRaw == nil && ($0.typeRaw == urlRaw || $0.typeRaw == imageRaw)
        })
        let items = try modelContext.fetch(descriptor)
        var covered: [ClipboardItem] = []
        for item in items where !item.isDeleted {
            if item.type == .url {
                guard LearnedSensitivityJudge.host(of: item.displayPreviewText) == siteKey else { continue }
                guard !item.metadataIsUnreadable, item.metadata.alwaysCovered != true else { continue }
            } else if item.type == .image {
                guard !item.metadataIsUnreadable else { continue }
                let meta = item.metadata
                guard meta.alwaysCovered != true, let pending = meta.pendingGIFSourceURL,
                      LearnedSensitivityJudge.host(of: pending) == siteKey else { continue }
            } else {
                continue
            }
            item.isNSFW = true
            item.updateMetadata { $0.alwaysCovered = true }
            covered.append(item)
        }
        guard !covered.isEmpty else { return [] }
        try saveOrRollback()
        StorageCachePurge.clearPlaintextMemos()
        for item in covered {
            ThumbnailService.invalidate(id: item.id)
            lastItemStore.clear(ifItemID: item.id)
        }
        return covered.map(\.id)
    }

    private func choosableClip(id: UUID) throws -> ClipboardItem? {
        var descriptor = FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try modelContext.fetch(descriptor).first
    }
}
