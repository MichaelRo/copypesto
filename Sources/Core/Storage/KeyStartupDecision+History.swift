// SPDX-License-Identifier: MIT
import Foundation
import SwiftData

public extension KeyStartupDecision {
    /// Judges the key in the Keychain against the encrypted rows this history holds.
    static func current(in context: ModelContext) -> KeyStartupDecision {
        let blobCount = (try? context.fetchCount(FetchDescriptor<ClipboardBlob>())) ?? 0
        let previewCount = (try? context.fetchCount(FetchDescriptor<ClipboardItem>(
            predicate: #Predicate { $0.previewCiphertext != nil }
        ))) ?? 0
        let access = BlobEncryption.historyKeyAccess()
        let presence = access == .ready ? .present : BlobEncryption.keyPresence()
        return evaluate(
            presence: presence,
            encryptedRowCount: blobCount + previewCount,
            keyReads: access == .ready,
            canaryOpens: access == .ready ? keyOpensSomeHistory(in: context) : nil
        )
    }

    /// Whether nothing here was ever sealed. A store that cannot be counted may hold something, so the answer is no.
    static func holdsNoHistory(in context: ModelContext) -> Bool {
        do {
            return try context.fetchCount(FetchDescriptor<ClipboardItem>()) == 0
                && context.fetchCount(FetchDescriptor<ClipboardBlob>()) == 0
                && context.fetchCount(FetchDescriptor<Pinboard>()) == 0
        } catch {
            return false
        }
    }

    /// Whether the key opens at least one stored row. Looks at a few, so one damaged row does not count as a wrong key.
    /// The smallest clips are tried, not the first five stored: this runs at launch on the main thread, and five
    /// pictures of 100 MB would be read and decrypted before the shelf could open.
    static func keyOpensSomeHistory(in context: ModelContext) -> Bool? {
        var descriptor = FetchDescriptor<ClipboardItem>(
            predicate: #Predicate { $0.blob != nil },
            sortBy: [SortDescriptor(\.byteSize)]
        )
        descriptor.fetchLimit = 5
        guard let items = try? context.fetch(descriptor) else { return nil }
        let blobs = items.compactMap(\.blob)
        guard !blobs.isEmpty else { return nil }
        return blobs.contains { $0.decryptedData() != nil }
    }
}
