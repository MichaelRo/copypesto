// SPDX-License-Identifier: MIT
import Foundation
import SwiftData

public extension StorageService {
    /// Encrypts previews stored in plaintext (pre-ADR 0002 rows, legacy plaintext colors, and legacy plaintext
    /// `legacySensitivityMaskedPreview` columns). Idempotent; after running, zero previews remain in the clear on disk.
    @discardableResult
    func encryptLegacyPreviews() async throws -> Int {
        var changed = 0
        try await forEachClip(matching: FetchDescriptor<ClipboardItem>(
            predicate: #Predicate {
                ($0.previewCiphertext == nil && !$0.previewText.isEmpty) || $0.legacySensitivityMaskedPreview != nil
            }
        )) { item in
            let sourceText = item.legacySensitivityMaskedPreview ?? item.previewText
            guard !sourceText.isEmpty else {
                item.legacySensitivityMaskedPreview = nil
                return
            }
            let envelope = try encryption.encrypt(
                Data(sourceText.utf8),
                associatedData: BlobEncryption.associatedData(itemID: item.id, field: .preview)
            )
            item.previewCiphertext = envelope.ciphertext
            item.previewNonce = envelope.nonce
            item.previewAADBound = true
            item.previewText = ""
            item.legacySensitivityMaskedPreview = nil
            changed += 1
        }
        return changed
    }

    /// Seals the plaintext title, note, tag and page-title columns of clips saved before they were encrypted.
    /// Each clip is sealed, opened again and compared before its plaintext is cleared, so a failure
    /// leaves that clip as it was. Rows convert independently and in batches; idempotent.
    @discardableResult
    func sealItemMetadata(batchSize: Int = 50) async throws -> (sealed: Int, failed: Int) {
        var sealed = 0
        var failed = 0
        try await forEachClip(pageSize: batchSize) { item in
            guard item.metadataCiphertext == nil else { return }
            let before = item.legacyMetadata
            if before.isEmpty { return }
            item.updateMetadata { _ in }
            if item.metadataCiphertext != nil, item.metadata == before {
                sealed += 1
            } else {
                failed += 1
            }
        }
        return (sealed, failed)
    }
}
