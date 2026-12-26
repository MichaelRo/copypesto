// SPDX-License-Identifier: MIT
import Foundation

/// Multi-selection keyed by item identity. Positions shift whenever a new clip lands or a filter
/// changes, so an index-based selection acted on the wrong items.
public struct GridSelection: Equatable, Sendable {
    private var ids: Set<UUID> = []

    public init() {}

    public var count: Int {
        ids.count
    }

    public var isEmpty: Bool {
        ids.isEmpty
    }

    public func contains(_ id: UUID) -> Bool {
        ids.contains(id)
    }

    public mutating func toggle(_ id: UUID) {
        if !ids.insert(id).inserted { ids.remove(id) }
    }

    /// Adds what is shown, so clips picked before a search stay picked.
    public mutating func selectAll(_ visible: [UUID]) {
        ids.formUnion(visible)
    }

    public mutating func clear() {
        ids.removeAll()
    }

    /// A search or a filter only hides a picked clip; one that is gone, or behind a lock, is dropped.
    public mutating func prune(where isAvailable: (UUID) -> Bool) {
        let kept = ids.filter(isAvailable)
        if kept.count != ids.count { ids = kept }
    }

    public func ordered(in visible: [UUID]) -> [UUID] {
        ids.isEmpty ? [] : visible.filter { ids.contains($0) }
    }

    /// Every picked clip: those on the shelf in its order, then those a search or a filter hides, in history order.
    /// `history` is read only when something is hidden.
    public func ordered(shown: [UUID], history: () -> [UUID]) -> [UUID] {
        let visible = ordered(in: shown)
        guard visible.count < ids.count else { return visible }
        let seen = Set(visible)
        return visible + history().filter { ids.contains($0) && !seen.contains($0) }
    }

    public func hiddenCount(shown: [UUID]) -> Int {
        ids.isEmpty ? 0 : ids.count - ordered(in: shown).count
    }
}
