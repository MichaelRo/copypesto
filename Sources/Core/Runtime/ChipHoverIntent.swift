// SPDX-License-Identifier: MIT

/// When a row of icon-only chips shows a chip's name. One state for the whole row, not one per chip: resting on a chip
/// opens its name after a short dwell, moving to a neighbor while a name is open switches at once, and leaving the row
/// closes it after a short grace, so a pass across the row opens nothing and a jittery edge does not flicker.
public struct ChipHoverIntent<ID: Hashable & Sendable>: Equatable, Sendable {
    public static var dwell: Double {
        0.16
    }

    public static var grace: Double {
        0.12
    }

    public static var warmWindow: Double {
        0.45
    }

    public private(set) var expanded: ID?
    private var candidate: ID?
    private var candidateSince = 0.0
    private var leftAt: Double?
    private var closedAt: Double?

    public init() {}

    public var isPending: Bool {
        candidate != nil || leftAt != nil
    }

    /// The earliest uptime at which `tick(at:)` will change state, or `nil` when idle.
    public var nextDeadline: Double? {
        let openAt = candidate.map { _ in candidateSince + Self.dwell }
        let closeAt = leftAt.map { $0 + Self.grace }
        switch (openAt, closeAt) {
        case let (open?, close?): return min(open, close)
        case let (open?, nil): return open
        case let (nil, close?): return close
        case (nil, nil): return nil
        }
    }

    /// Seconds until the next scheduled transition from `now`, clamped to `0`, or `nil` when idle.
    public func nextDelay(at now: Double) -> Double? {
        nextDeadline.map { max(0, $0 - now) }
    }

    public mutating func pointerMoved(over id: ID?, at now: Double) {
        guard let id else {
            candidate = nil
            if expanded != nil, leftAt == nil { leftAt = now }
            return
        }
        leftAt = nil
        if id == expanded {
            candidate = nil
            return
        }
        if expanded != nil {
            expanded = id
            candidate = nil
            return
        }
        if let closedAt, now - closedAt < Self.warmWindow {
            expanded = id
            candidate = nil
            return
        }
        if candidate != id {
            candidate = id
            candidateSince = now
        }
    }

    public mutating func tick(at now: Double) {
        if let candidate, now - candidateSince >= Self.dwell {
            expanded = candidate
            self.candidate = nil
        }
        if let leftAt, now - leftAt >= Self.grace {
            expanded = nil
            closedAt = now
            self.leftAt = nil
        }
    }

    /// Drops state referencing chips that are no longer present in the row, preserving a valid hover on a remaining
    /// chip.
    public mutating func prune(keeping validIDs: Set<ID>) {
        if let expanded, !validIDs.contains(expanded) {
            self.expanded = nil
            leftAt = nil
        }
        if let candidate, !validIDs.contains(candidate) {
            self.candidate = nil
        }
    }

    public mutating func reset() {
        self = ChipHoverIntent()
    }
}
