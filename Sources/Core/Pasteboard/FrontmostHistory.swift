// SPDX-License-Identifier: MIT
import Foundation
import Synchronization

public final class FrontmostHistory: Sendable {
    private static let capacity = 64

    private struct Entry {
        let bundleID: String
        let at: Date
        let changeCount: Int?
    }

    private let entries = Mutex<[Entry]>([])

    public init() {}

    public func record(_ bundleID: String?, at date: Date = .now, changeCount: Int? = nil) {
        guard let bundleID else { return }
        entries.withLock {
            $0.append(Entry(bundleID: bundleID, at: date, changeCount: changeCount))
            if $0.count > Self.capacity { $0.removeFirst($0.count - Self.capacity) }
        }
    }

    /// Every app that was frontmost at some moment in the last `interval` seconds.
    /// If `currentChangeCount` is provided, a non-excluded app that lost focus before a subsequent copy occurred
    /// is not considered the source of that copy; excluded apps (such as password managers) remain eligible across the
    /// window so a copy written right after their panel closes is still blocked.
    public func bundleIDs(
        within interval: TimeInterval,
        of now: Date = .now,
        currentChangeCount: Int? = nil,
        alwaysInclude: (String) -> Bool = { ExclusionRules.defaultExcludedBundleIDs.contains($0) }
    )
        -> [String]
    {
        entries.withLock { entries in
            entries.indices.compactMap { index in
                let bundleID = entries[index].bundleID
                let leftAt = entries.indices.contains(index + 1) ? entries[index + 1].at : nil
                guard let leftAt else { return bundleID }
                guard now.timeIntervalSince(leftAt) <= interval else { return nil }
                if !alwaysInclude(bundleID),
                   let currentChangeCount,
                   let nextChangeCount = entries[index + 1].changeCount,
                   currentChangeCount > nextChangeCount
                {
                    return nil
                }
                return bundleID
            }
        }
    }
}
