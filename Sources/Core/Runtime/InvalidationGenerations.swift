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
    /// What `perItem` held at the last retryable clear, so a clip that changed before it is still told apart.
    private var beforeClear: [UUID: UInt64] = [:]

    func token(for id: UUID) -> Token {
        Token(purgeGlobal: purgeGlobal, retryableGlobal: retryableGlobal, item: perItem[id] ?? 0)
    }

    /// True only when a retryable clear (such as Clear History keeping pinned clips) occurred since `prior` and no
    /// non-retryable purge (History Lock, Clear Everything, Key Recovery) occurred.
    func shouldRetryAfterGlobalClear(of id: UUID, since prior: Token) -> Bool {
        guard purgeGlobal == prior.purgeGlobal, retryableGlobal != prior.retryableGlobal else { return false }
        return perItem[id] == nil && (beforeClear[id] ?? 0) == prior.item
    }

    /// Past the limit, work in flight for clips nobody changed may run again.
    mutating func invalidate(id: UUID) {
        if perItem.count >= Self.maxItems, perItem[id] == nil { invalidateAll(retryable: true) }
        perItem[id, default: 0] &+= 1
    }

    mutating func invalidateAll(retryable: Bool = false) {
        if retryable {
            retryableGlobal &+= 1
            beforeClear = perItem
        } else {
            purgeGlobal &+= 1
            beforeClear = [:]
        }
        perItem.removeAll(keepingCapacity: true)
    }
}
