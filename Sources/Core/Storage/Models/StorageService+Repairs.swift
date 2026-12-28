// SPDX-License-Identifier: MIT
#if os(macOS)
import AppKit
#endif
import CryptoKit
import Foundation
import SwiftData

public extension StorageService {
    /// Fixes clips stored wrong by two old bugs (ADR 0002). A number such as `20231234`, a reference such as `#178` or
    /// a word such as `decade` was read as a colour (and a colour keeps its preview in the clear): every colour clip
    /// is read again with today's rules. A rich-text record imported from Paste kept an RTF blob and no
    /// preview, so its card showed a title and nothing else. Idempotent; a clip that cannot be fixed is left alone.
    func repairMisreadClips() async throws -> (reclassified: Int, rebuilt: Int) {
        let reclassified = try await reclassifyNumbersStoredAsColours()
        #if os(macOS)
        let rebuilt = try await rebuildEmptyRichTextClips()
        #else
        let rebuilt = 0
        #endif
        try removeSampleSnippetsPinboard()
        try ensureSnippetsCollection()
        return (reclassified, rebuilt)
    }

    /// Rewrites the masks an older version stored, which repeated the badge's label ("API key •••• (45 characters
    /// hidden)"), to dots and a count. A string rewrite, not a new scan: it needs no key and covers a picture whose
    /// text
    /// held a secret. Idempotent; returns how many clips changed.
    func modernizeSecretMasks() async throws -> Int {
        var changed = 0
        try await forEachClip(matching: FetchDescriptor<ClipboardItem>(
            predicate: #Predicate { $0.sensitivityRaw != nil || $0.legacySensitivityMaskedPreview != nil }
        )) { item in
            guard let stored = item.sensitivityMaskedPreview else { return }
            let modern = SensitiveContentDetector.modernisedMask(stored)
            guard modern != stored else { return }
            let envelope = try sealPreview(Data(modern.utf8), itemID: item.id)
            item.previewCiphertext = envelope.ciphertext
            item.previewNonce = envelope.nonce
            item.previewAADBound = true
            item.previewText = ""
            item.legacySensitivityMaskedPreview = nil
            changed += 1
        }
        return changed
    }

    /// Scans stored image OCR previews and `RecognizedTextStore` files for secrets that an older build did not flag.
    /// Masks any match and deletes its sealed OCR file. Idempotent; returns how many clips were masked.
    func scanRecognizedTextSecrets() async throws -> Int {
        let imageRaw = ClipboardType.image.rawValue
        var masked = 0
        var idsToDelete: [UUID] = []
        try await forEachClip(matching: FetchDescriptor<ClipboardItem>(
            predicate: #Predicate { $0.typeRaw == imageRaw && $0.sensitivityRaw == nil }
        )) { item in
            let text = recognizedTexts.exists(for: item.id)
                ? recognizedTexts.load(for: item.id)
                : item.displayPreviewText
            guard let text, !text.isEmpty,
                  let sensitivity = SensitiveContentDetector.detectAnywhere(in: text) else { return }
            let sealed = try storedPreview(
                for: item.id, clipType: .image, sensitivity: sensitivity, preview: sensitivity.maskedPreview
            )
            item.sensitivityRaw = sensitivity.category.rawValue
            item.legacySensitivityMaskedPreview = sealed.envelope == nil ? sensitivity.maskedPreview : nil
            item.previewText = sealed.plain
            item.previewCiphertext = sealed.envelope?.ciphertext
            item.previewNonce = sealed.envelope?.nonce
            item.previewAADBound = sealed.envelope != nil
            idsToDelete.append(item.id)
            masked += 1
        }
        if !idsToDelete.isEmpty {
            recognizedTexts.delete(ids: idsToDelete)
        }
        return masked
    }

    private func removeSampleSnippetsPinboard() throws {
        let snippetsName = FirstRunSamples.collectionName
        let boards = try modelContext.fetch(FetchDescriptor<Pinboard>(
            predicate: #Predicate { $0.name == snippetsName && !$0.isSmart }
        ))
        for board in boards {
            let boardID = board.id
            let members = try modelContext.fetch(FetchDescriptor<ClipboardItem>(
                predicate: #Predicate { $0.collectionID == boardID }
            ))
            let onlySamples = members.allSatisfy { $0.customTitle == FirstRunSamples.snippetTitle }
            guard onlySamples else { continue }
            for member in members {
                member.collectionID = nil
            }
            modelContext.delete(board)
        }
        if modelContext.hasChanges {
            try saveOrRollback()
        }
    }

    private func reclassifyNumbersStoredAsColours() async throws -> Int {
        let colorRaw = ClipboardType.color.rawValue
        var changed = 0
        try await forEachClip(matching: FetchDescriptor<ClipboardItem>(
            predicate: #Predicate { $0.typeRaw == colorRaw }
        )) { item in
            let rawText = item.displayPreviewText
            let text = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return }
            let reading = ContentClassifier.classify(text: text)
            guard reading.type != .color || !ColorPreviewPolicy.mayStoreInTheClear(text) else { return }
            let sensitivity = SensitiveContentDetector.detect(in: text)
            let preview = sensitivity?.maskedPreview ?? String(rawText.prefix(500))
            let sealed = try storedPreview(
                for: item.id, clipType: reading.type, sensitivity: sensitivity, preview: preview
            )
            item.sensitivityRaw = sensitivity?.category.rawValue
            item.legacySensitivityMaskedPreview = sealed.envelope == nil ? sensitivity?.maskedPreview : nil
            item.previewText = sealed.plain
            item.previewCiphertext = sealed.envelope?.ciphertext
            item.previewNonce = sealed.envelope?.nonce
            item.previewAADBound = sealed.envelope != nil
            item.typeRaw = reading.type.rawValue
            item.detectedLanguage = reading.type == .code || reading.type == .text ? reading.detectedLanguage : nil
            item.textLength = text.count
            changed += 1
        }
        return changed
    }

    #if os(macOS)
    private func rebuildEmptyRichTextClips() async throws -> Int {
        let textRaw = ClipboardType.text.rawValue
        let ids = try modelContext.fetchIdentifiers(FetchDescriptor<ClipboardItem>(
            predicate: #Predicate {
                $0.typeRaw == textRaw && $0.previewCiphertext == nil && $0.previewText.isEmpty && $0
                    .sensitivityRaw == nil
            }
        ))
        var rebuilt = 0
        for start in stride(from: 0, to: ids.count, by: 50) {
            let page = Array(ids[start..<min(start + 50, ids.count)])
            let items = try modelContext.fetch(FetchDescriptor<ClipboardItem>(
                predicate: #Predicate { page.contains($0.persistentModelID) }
            ))
            for item in items {
                let didRebuild = try await rebuildRichTextClip(item)
                if didRebuild { rebuilt += 1 }
            }
            try saveOrRollback()
            await Task.yield()
        }
        return rebuilt
    }

    private func rebuildRichTextClip(_ item: ClipboardItem) async throws -> Bool {
        guard let blob = item.blob,
              let kind = Self.richTextType(for: blob.mimeType),
              let data = blob.decryptedData(),
              let flattened = await RichTextFlattener.plainText(from: data, type: kind) else { return false }
        let text = flattened.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return false }

        let payload = Data(text.utf8)
        let blobEnvelope = try encryption.encrypt(
            payload, associatedData: BlobEncryption.associatedData(itemID: item.id, field: .blob)
        )
        let classified = ContentClassifier.classify(text: text)
        let sensitivity = SensitiveContentDetector.detect(in: text)
        let preview = sensitivity?.maskedPreview ?? String(text.prefix(500))
        let sealed = try storedPreview(
            for: item.id, clipType: classified.type, sensitivity: sensitivity, preview: preview
        )

        blob.encryptedData = blobEnvelope.ciphertext
        blob.nonceData = blobEnvelope.nonce
        blob.mimeType = NSPasteboard.PasteboardType.string.rawValue
        blob.aadBound = true
        item.typeRaw = classified.type.rawValue
        item.detectedLanguage = classified.detectedLanguage
        item.byteSize = payload.count
        item.textLength = classified.type == .text || classified.type == .code ? text.count : 0
        let digest = payload.sha256Hex
        item.contentHash = ContentHash.stored(digest, key: try? encryption.loadOrCreateKey())
        item.sensitivityRaw = sensitivity?.category.rawValue
        item.legacySensitivityMaskedPreview = sealed.envelope == nil ? sensitivity?.maskedPreview : nil
        item.previewText = sealed.plain
        item.previewCiphertext = sealed.envelope?.ciphertext
        item.previewNonce = sealed.envelope?.nonce
        item.previewAADBound = sealed.envelope != nil
        return true
    }

    private static func richTextType(for mimeType: String) -> NSPasteboard.PasteboardType? {
        switch mimeType {
        case NSPasteboard.PasteboardType.rtf.rawValue: .rtf
        case NSPasteboard.PasteboardType.rtfd.rawValue: .rtfd
        default: nil
        }
    }
    #endif
}
