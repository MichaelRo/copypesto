// SPDX-License-Identifier: MIT
import Foundation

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
}
