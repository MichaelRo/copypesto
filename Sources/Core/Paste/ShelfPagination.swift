// SPDX-License-Identifier: MIT
import Foundation

/// Pagination math for the shelf and floating window grid: keeps `displayLimit` aligned with restored focus,
/// "Show in History" jumps, and infinite-scroll pagination.
public enum ShelfPagination: Sendable {
    public static let initialLimit = 60
    public static let pageIncrement = 200

    public static func limitToInclude(index: Int, currentLimit: Int) -> Int {
        guard index >= 0 else { return currentLimit }
        var limit = max(currentLimit, initialLimit)
        while limit <= index {
            limit += pageIncrement
        }
        return limit
    }

    public static func nextLimit(after currentLimit: Int, total: Int) -> Int {
        guard total > currentLimit else { return currentLimit }
        return currentLimit + pageIncrement
    }
}
