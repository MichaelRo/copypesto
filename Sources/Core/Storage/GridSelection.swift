// SPDX-License-Identifier: MIT
import Foundation

/// Multi-selection keyed by item identity. Positions shift whenever a new clip lands or a filter
/// changes, so an index-based selection acted on the wrong items.
public struct GridSelection: Equatable, Sendable {
    /// Every picked clip, also those a search or a filter hides, first picked first. Paste One by One, Paste All and
    /// Copy follow it.
    public private(set) var inPickOrder: [UUID] = []
    /// The place of each clip in `inPickOrder`, from 1, so a card finds its own without a walk over the others.
    private var numbers: [UUID: Int] = [:]

    public init() {}

    public init(_ picked: [UUID]) {
        selectAll(picked)
    }

    public var count: Int {
        inPickOrder.count
    }

    public var isEmpty: Bool {
        inPickOrder.isEmpty
    }

    public func contains(_ id: UUID) -> Bool {
        numbers[id] != nil
    }

    /// What a picked card shows: 1 is pasted first.
    public func number(of id: UUID) -> Int? {
        numbers[id]
    }

    public mutating func toggle(_ id: UUID) {
        if contains(id) {
            keep { $0 != id }
        } else {
            append(id)
        }
    }

    /// Adds what is shown, so clips picked before a search stay picked and keep their place.
    public mutating func selectAll(_ visible: [UUID]) {
        for id in visible where !contains(id) {
            append(id)
        }
    }

    public mutating func clear() {
        inPickOrder.removeAll()
        numbers.removeAll()
    }

    /// A search or a filter only hides a picked clip; one that is gone, or behind a lock, is dropped.
    public mutating func prune(where isAvailable: (UUID) -> Bool) {
        keep(isAvailable)
    }

    public func hiddenCount(shown: [UUID]) -> Int {
        isEmpty ? 0 : count - shown.count { contains($0) }
    }

    private mutating func append(_ id: UUID) {
        inPickOrder.append(id)
        numbers[id] = inPickOrder.count
    }

    private mutating func keep(_ isKept: (UUID) -> Bool) {
        let kept = inPickOrder.filter(isKept)
        guard kept.count != count else { return }
        clear()
        kept.forEach { append($0) }
    }
}
