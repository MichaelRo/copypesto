// SPDX-License-Identifier: MIT
import Foundation
import SwiftData

/// How a plain collection lists its clips: the ones the person placed by hand first, in that order, then the rest,
/// by when they were first copied, newest first, so a paste does not move a clip inside a collection (only the
/// history puts it in front). The hand order lives in sealed metadata, so it is read once per clip rather than inside
/// the comparison, which read it about 20,000 times to sort 1,000 clips.
public enum CollectionOrder {
    private struct Keyed {
        let item: ClipboardItem
        let order: Int
        let copiedAt: Date
    }

    /// Lexicographical comparison identical to `a.uuidString < b.uuidString` without allocating two 36-byte Strings.
    @inline(__always)
    static func compareUUID(_ a: UUID, _ b: UUID) -> Bool {
        withUnsafeBytes(of: a.uuid) { lhs in
            withUnsafeBytes(of: b.uuid) { rhs in
                memcmp(lhs.baseAddress, rhs.baseAddress, 16) < 0
            }
        }
    }

    public static func sorted(_ items: [ClipboardItem]) -> [ClipboardItem] {
        sorted(items, prewarmed: false)
    }

    static func top(_ limit: Int, of items: [ClipboardItem], prewarmed: Bool = false) -> [ClipboardItem] {
        Array(sorted(items, prewarmed: prewarmed).prefix(limit))
    }

    private static func sorted(_ items: [ClipboardItem], prewarmed: Bool) -> [ClipboardItem] {
        if !prewarmed, items.count >= 8 {
            warmMetadata(for: items)
        }
        return items
            .map { item in
                let metadata = item.metadata
                return Keyed(
                    item: item, order: metadata.collectionOrder ?? Int.max,
                    copiedAt: metadata.copiedAt ?? item.timestamp
                )
            }
            .sorted { a, b in
                if a.order != b.order { return a.order < b.order }
                if a.copiedAt != b.copiedAt { return a.copiedAt > b.copiedAt }
                return compareUUID(a.item.id, b.item.id)
            }
            .map(\.item)
    }

    static func warmMetadata(for items: [ClipboardItem]) {
        var envelopes: [PreviewTextCache.MetadataEnvelope] = []
        envelopes.reserveCapacity(items.count)
        for item in items {
            if let ciphertext = item.metadataCiphertext, let nonce = item.metadataNonce {
                envelopes.append(PreviewTextCache.MetadataEnvelope(id: item.id, nonce: nonce, ciphertext: ciphertext))
            }
        }
        PreviewTextCache.shared.warmMetadata(envelopes)
    }

    public static func sortedRows(_ rows: [HistoryRow]) -> [HistoryRow] {
        rows.sorted { a, b in
            let orderA = a.collectionOrder ?? Int.max
            let orderB = b.collectionOrder ?? Int.max
            if orderA != orderB { return orderA < orderB }
            if a.copiedAt != b.copiedAt { return a.copiedAt > b.copiedAt }
            return compareUUID(a.id, b.id)
        }
    }

    /// Computes `collectionOrder` values for `count` clips newly added or moved into `collectionID` so they land at
    /// the top of the collection (in order) instead of sinking to the bottom behind manually reordered clips.
    ///
    /// When `collectionID` already has manually ordered clips (minimum order `m`), returns `[m - count, ..., m - 1]`,
    /// which stays compatible with older synced clients that treat `nil` as `Int.max`. When the collection has no
    /// manual order yet, returns `nil` for each slot so natural newest-first ordering applies.
    public static func ordersForNewlyAdded(
        count: Int, into collectionID: UUID, in context: ModelContext, excluding movingIDs: Set<UUID> = []
    )
    -> [Int?] {
        guard count > 0 else { return [] }
        let descriptor = FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.collectionID == collectionID })
        let existing = (try? context.fetch(descriptor)) ?? []
        if existing.count >= 8 {
            warmMetadata(for: existing)
        }
        var minOrder: Int?
        for item in existing where !movingIDs.contains(item.id) {
            if let order = item.collectionOrder {
                minOrder = minOrder.map { min($0, order) } ?? order
            }
        }
        guard let floor = minOrder else {
            return Array(repeating: nil, count: count)
        }
        let (rawStart, overflowed) = floor.subtractingReportingOverflow(count)
        if overflowed {
            // Re-baseline safely if an imported/synced clip ever carried an extreme negative order.
            return (0..<count).map { Int.min + $0 }
        }
        return (0..<count).map { rawStart + $0 }
    }
}
