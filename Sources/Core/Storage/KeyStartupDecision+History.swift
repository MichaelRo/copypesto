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

    /// Prefers recent clips under 256 KB whose pages overlap the initial fetch rather than faulting cold old blobs;
    /// falls back to smallest-by-`byteSize` only when no clip fits under the 256 KB threshold (P1-5).
    static func sample(in context: ModelContext) -> HistoryKeySample {
        let maxFastBytes = 262_144
        var fast = FetchDescriptor<ClipboardItem>(
            predicate: #Predicate { $0.blob != nil && $0.byteSize <= maxFastBytes },
            sortBy: [SortDescriptor(\.timestamp, order: .reverse)]
        )
        fast.fetchLimit = 5
        if let recent = try? context.fetch(fast), !recent.isEmpty {
            return HistoryKeySample(rows: recent.compactMap(\.blob).map(\.keySampleRow))
        }
        var descriptor = FetchDescriptor<ClipboardItem>(
            predicate: #Predicate { $0.blob != nil },
            sortBy: [SortDescriptor(\.byteSize)]
        )
        descriptor.fetchLimit = 5
        guard let items = try? context.fetch(descriptor) else { return .none }
        return HistoryKeySample(rows: items.compactMap(\.blob).map(\.keySampleRow))
    }
}
