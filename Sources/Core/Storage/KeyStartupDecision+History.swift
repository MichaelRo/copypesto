// SPDX-License-Identifier: MIT
import Foundation
import SwiftData

public extension KeyStartupDecision {
    /// Judges the keys in the Keychain against the encrypted rows this history holds.
    static func current(in context: ModelContext) -> KeyStartupDecision {
        let blobCount = (try? context.fetchCount(FetchDescriptor<ClipboardBlob>())) ?? 0
        let previewCount = (try? context.fetchCount(FetchDescriptor<ClipboardItem>(
            predicate: #Predicate { $0.previewCiphertext != nil }
        ))) ?? 0
        return judge(
            BlobEncryption.historyKeyAccess(sample: sample(in: context)), encryptedRowCount: blobCount + previewCount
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

    /// The smallest clips are tried, not the first five stored: this runs at launch on the main thread, and five
    /// pictures of 100 MB would be read and decrypted before the shelf could open.
    static func sample(in context: ModelContext) -> HistoryKeySample {
        var descriptor = FetchDescriptor<ClipboardItem>(
            predicate: #Predicate { $0.blob != nil },
            sortBy: [SortDescriptor(\.byteSize)]
        )
        descriptor.fetchLimit = 5
        guard let items = try? context.fetch(descriptor) else { return .none }
        return HistoryKeySample(rows: items.compactMap(\.blob).map(\.keySampleRow))
    }
}
