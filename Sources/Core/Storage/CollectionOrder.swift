// SPDX-License-Identifier: MIT
import Foundation
import SwiftData

/// How a plain collection lists its clips: the ones the person placed by hand first, in that order, then the rest,
/// by when they were first copied, newest first, so a paste does not move a clip inside a collection (only the
/// history puts it in front). The hand order lives in sealed metadata, so it is read once per clip rather than inside
/// the comparison, which read it about 20,000 times to sort 1,000 clips.
public enum CollectionOrder {
    /// Gap between consecutive hand-placed ranks so typical single-clip reorders mutate only 1 row instead of
    /// re-sealing every clip in the collection. Renormalizes automatically if a gap is ever exhausted.
    public static let rankStride = 1024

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
    /// When `collectionID` already has manually ordered clips (minimum order `m`), returns `rankStride`-spaced ranks
    /// strictly below `m` (`[m - count * rankStride, ..., m - rankStride]`), staying compatible with older synced
    /// clients that treat `nil` as `Int.max` while keeping room for O(1) midpoint reorders. When the collection has no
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
        let (totalSpan, mulOverflow) = rankStride.multipliedReportingOverflow(by: count)
        let (rawStart, subOverflow) = floor.subtractingReportingOverflow(totalSpan)
        if mulOverflow || subOverflow {
            let (fallbackStart, fallbackOverflow) = floor.subtractingReportingOverflow(count)
            if fallbackOverflow {
                return (0..<count).map { Int.min + $0 }
            }
            return (0..<count).map { fallbackStart + $0 }
        }
        return (0..<count).map { rawStart + $0 * rankStride }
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
