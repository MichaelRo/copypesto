// SPDX-License-Identifier: MIT
import Foundation

extension StorageService {
    /// Saves, and when that fails drops the pending changes: SwiftData keeps them in this actor's context, so the next
    /// unrelated save would otherwise commit a half-made clip.
    func saveOrRollback() throws {
        try modelContext.saveOrRollback()
    }

    /// Drops registered objects from memory after large bulk operations (e.g. seeding).
    public func clearModelContext() {
        modelContext.rollback()
    }

    func sealPreview(_ data: Data, itemID: UUID) throws -> BlobEncryption.EncryptedEnvelope {
        let associatedData = BlobEncryption.associatedData(itemID: itemID, field: .preview)
        if let previewSealer { return try previewSealer(data, associatedData) }
        return try encryption.encrypt(data, associatedData: associatedData)
    }

    /// Every non-empty preview — including colors and masked secret previews — is stored as AES-GCM ciphertext bound
    /// to `itemID`, leaving zero plaintext previews in the SQLite store (ADR 0002).
    func storedPreview(
        for itemID: UUID, clipType _: ClipboardType, sensitivity _: SensitiveContentDetector.Result?, preview: String
    ) throws
    -> (plain: String, envelope: BlobEncryption.EncryptedEnvelope?) {
        if !preview.isEmpty, let data = preview.data(using: .utf8) {
            return try ("", sealPreview(data, itemID: itemID))
        }
        return (preview, nil)
    }
}
