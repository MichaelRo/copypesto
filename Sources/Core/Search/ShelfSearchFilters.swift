// SPDX-License-Identifier: MIT
import Foundation

/// The shelf's active search filters, kept as one value type so `apply`, `matches`, and `clear` stay in step.
/// Kept separate from `searchText` so typing a keystroke does not invalidate observers that read only filter state.
public struct ShelfSearchFilters: Equatable, Sendable {
    public var types: Set<String> = []
    public var date: SearchDateFilter = .all
    public var showsCustomDateRange = false
    public var sources: Set<String> = []
    public var showHiddenNSFW = false
    public var sensitiveOnly = false
    public var remoteOnly = false

    public init(
        types: Set<String> = [],
        date: SearchDateFilter = .all,
        showsCustomDateRange: Bool = false,
        sources: Set<String> = [],
        showHiddenNSFW: Bool = false,
        sensitiveOnly: Bool = false,
        remoteOnly: Bool = false
    ) {
        self.types = types
        self.date = date
        self.showsCustomDateRange = showsCustomDateRange
        self.sources = sources
        self.showHiddenNSFW = showHiddenNSFW
        self.sensitiveOnly = sensitiveOnly
        self.remoteOnly = remoteOnly
    }

    /// True when no filter is narrowing search results.
    public var isEmpty: Bool {
        types.isEmpty && date == .all && sources.isEmpty && !showHiddenNSFW && !sensitiveOnly && !remoteOnly
    }

    /// True when a chip is narrowing which clips are listed. `showHiddenNSFW` widens the results rather than
    /// narrowing them, so it does not count.
    public var narrowsResults: Bool {
        !(types.isEmpty && date == .all && sources.isEmpty && !sensitiveOnly && !remoteOnly)
    }

    public mutating func apply(_ query: AskPestoQuery) {
        types = Set(query.types.map(\.rawValue))
        date = query.range
        sensitiveOnly = query.sensitiveOnly
        remoteOnly = query.remoteOnly
    }

    public func matches(_ query: AskPestoQuery) -> Bool {
        Set(query.types.map(\.rawValue)) == types
            && query.range == date
            && query.sensitiveOnly == sensitiveOnly
            && query.remoteOnly == remoteOnly
    }

    public mutating func clear() {
        self = Self()
    }
}
