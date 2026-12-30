// SPDX-License-Identifier: MIT
import Foundation

/// How a plain collection lists its clips: newly added and unplaced clips first, by when they were first copied
/// (newest first, so a paste does not move a clip inside a collection — only the history puts it in front), followed
/// by clips the person placed by hand in their manual order. The hand order lives in sealed metadata, so it is read
/// once per clip rather than inside the comparison, which read it about 20,000 times to sort 1,000 clips.
public enum CollectionOrder {
    /// Gap between consecutive hand-placed ranks so typical single-clip reorders mutate only 1 row instead of
    /// re-sealing every clip in the collection. Renormalizes automatically if a gap is ever exhausted.
    public static let rankStride = 1024

    struct SortKey {
        let id: UUID
        let order: Int?
        let copiedAt: Date
    }

    private struct Keyed {
        let item: ClipboardItem
        let key: SortKey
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

    /// Single source of truth for plain-collection ordering shared by `CollectionOrder.sorted` and
    /// `HistoryIndex.matchPlainCollection`: unplaced (`nil`) clips sort first (newest first by `copiedAt`), followed
    /// by manually placed clips in ascending `order`, then `copiedAt` descending and UUID tie-breaker.
    @inline(__always)
    static func isOrderedBefore(_ lhs: SortKey, _ rhs: SortKey) -> Bool {
        switch (lhs.order, rhs.order) {
        case (nil, .some): return true
        case (.some, nil): return false
        case let (.some(a), .some(b)) where a != b: return a < b
        default: break
        }
        if lhs.copiedAt != rhs.copiedAt { return lhs.copiedAt > rhs.copiedAt }
        return compareUUID(lhs.id, rhs.id)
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
                    item: item,
                    key: SortKey(
                        id: item.id, order: metadata.collectionOrder,
                        copiedAt: metadata.copiedAt ?? item.timestamp
                    )
                )
            }
            .sorted { isOrderedBefore($0.key, $1.key) }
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

    /// Computes minimal `collectionOrder` updates for moving `sourceID` relative to `targetID` inside `items`.
    /// When neighboring ranks already have a gap, returns a single `[sourceID: midpoint]` update (O(1) AES-GCM seals,
    /// Undo snapshots, and Sync outbox rows); otherwise assigns clean `rankStride`-spaced ranks to changed rows.
    public static func reorderUpdates(
        in items: [ClipboardItem],
        moving sourceID: UUID,
        relativeTo targetID: UUID,
        side: CollectionReorder.Side
    )
    -> [UUID: Int] {
        let sortedItems = sorted(items)
        let currentIDs = sortedItems.map(\.id)
        let reordered = CollectionReorder.order(currentIDs, moving: sourceID, relativeTo: targetID, side: side)
        guard reordered != currentIDs, let newIndex = reordered.firstIndex(of: sourceID) else { return [:] }

        let byID = Dictionary(sortedItems.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let allOthersRanked = reordered.allSatisfy { id in
            id == sourceID || byID[id]?.collectionOrder != nil
        }

        if allOthersRanked, reordered.count > 1 {
            if newIndex == 0,
               let nextRank = byID[reordered[1]]?.collectionOrder,
               nextRank > Int.min + rankStride
            {
                return [sourceID: nextRank - rankStride]
            }
            if newIndex == reordered.count - 1,
               let prevRank = byID[reordered[newIndex - 1]]?.collectionOrder,
               prevRank < Int.max - rankStride
            {
                return [sourceID: prevRank + rankStride]
            }
            if newIndex > 0, newIndex < reordered.count - 1,
               let prevRank = byID[reordered[newIndex - 1]]?.collectionOrder,
               let nextRank = byID[reordered[newIndex + 1]]?.collectionOrder
            {
                let (gap, overflow) = nextRank.subtractingReportingOverflow(prevRank)
                if overflow {
                    return [sourceID: prevRank / 2 + nextRank / 2]
                }
                if gap > 1 {
                    return [sourceID: prevRank + gap / 2]
                }
            }
        }

        var updates: [UUID: Int] = [:]
        for (offset, id) in reordered.enumerated() {
            let targetRank = offset * rankStride
            if byID[id]?.collectionOrder != targetRank {
                updates[id] = targetRank
            }
        }
        return updates
    }
}
