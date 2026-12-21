// SPDX-License-Identifier: MIT
import Foundation

/// Tells work that started before an invalidation from work that started after it, so a late result for a deleted or
/// changed item is not cached. Past `maxItems` tracked items every item is invalidated instead.
struct InvalidationGenerations {
    struct Token: Equatable {
        fileprivate let global: UInt64
        fileprivate let item: UInt64
    }

    private static let maxItems = 1024
    private var global: UInt64 = 0
    private var perItem: [UUID: UInt64] = [:]

    func token(for id: UUID) -> Token {
        Token(global: global, item: perItem[id] ?? 0)
    }

    func wasGloballyInvalidated(since prior: Token) -> Bool {
        global != prior.global
    }

    mutating func invalidate(id: UUID) {
        if perItem.count >= Self.maxItems, perItem[id] == nil {
            invalidateAll()
        } else {
            perItem[id, default: 0] &+= 1
        }
    }

    mutating func invalidateAll() {
        global &+= 1
        perItem.removeAll(keepingCapacity: true)
    }
}
