// SPDX-License-Identifier: MIT
import Foundation

/// Multi-selection keyed by item identity. Positions shift whenever a new clip lands or a filter
/// changes, so an index-based selection acted on the wrong items.
public struct GridSelection: Equatable, Sendable {
    public private(set) var ids: Set<UUID> = []
    /// Every picked clip, also those a search or a filter hides, first picked first. Paste One by One, Paste All and
    /// Copy follow it.
    public private(set) var inPickOrder: [UUID] = []

    public init() {}

    public init(_ picked: [UUID]) {
        selectAll(picked)
    }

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
        if ids.insert(id).inserted {
            inPickOrder.append(id)
        } else {
            ids.remove(id)
            inPickOrder.removeAll { $0 == id }
        }
    }

    /// Adds what is shown, so clips picked before a search stay picked and keep their place.
    public mutating func selectAll(_ visible: [UUID]) {
        for id in visible where ids.insert(id).inserted {
            inPickOrder.append(id)
        }
    }

    public mutating func clear() {
        ids.removeAll()
        inPickOrder.removeAll()
    }

    /// A search or a filter only hides a picked clip; one that is gone, or behind a lock, is dropped.
    public mutating func prune(where isAvailable: (UUID) -> Bool) {
        let kept = inPickOrder.filter(isAvailable)
        guard kept.count != ids.count else { return }
        inPickOrder = kept
        ids = Set(kept)
    }

    public func hiddenCount(shown: [UUID]) -> Int {
        ids.isEmpty ? 0 : ids.count - shown.count { ids.contains($0) }
    }
}
