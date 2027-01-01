// SPDX-License-Identifier: MIT
import Foundation

/// Tells work that started before an invalidation from work that started after it, so a late result for a deleted or
/// changed item is not cached. Past `maxItems` tracked items every item is invalidated instead.
struct InvalidationGenerations {
    struct Token: Equatable {
        fileprivate let purgeGlobal: UInt64
        fileprivate let retryableGlobal: UInt64
        fileprivate let item: UInt64
    }

    private static let maxItems = 1024
    private var purgeGlobal: UInt64 = 0
    private var retryableGlobal: UInt64 = 0
    private var perItem: [UUID: UInt64] = [:]

    func token(for id: UUID) -> Token {
        Token(purgeGlobal: purgeGlobal, retryableGlobal: retryableGlobal, item: perItem[id] ?? 0)
    }

    /// True only when a retryable clear (such as Clear History keeping pinned clips) occurred since `prior` and no
    /// non-retryable purge (History Lock, Clear Everything, Key Recovery) occurred.
    func shouldRetryAfterGlobalClear(since prior: Token) -> Bool {
        purgeGlobal == prior.purgeGlobal && retryableGlobal != prior.retryableGlobal
    }

    /// Past the limit the work in flight is for clips nobody changed, so it may run again.
    mutating func invalidate(id: UUID) {
        if perItem.count >= Self.maxItems, perItem[id] == nil {
            invalidateAll(retryable: true)
        } else {
            perItem[id, default: 0] &+= 1
        }
    }

    mutating func invalidateAll(retryable: Bool = false) {
        if retryable {
            retryableGlobal &+= 1
        } else {
            purgeGlobal &+= 1
        }
        perItem.removeAll(keepingCapacity: true)
    }
}
