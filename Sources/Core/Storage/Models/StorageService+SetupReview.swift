// SPDX-License-Identifier: MIT
import Foundation
import SwiftData

public struct SetupReviewCounts: Sendable, Equatable {
    public let pinned: Int
    public let linksCopied: SetupFacts.Count
}

public extension StorageService {
    /// Counts for Review Your Setup's live evidence rows: pinned clips (snippets are pinned too) and the links used in
    /// the past two weeks with how many different days. Counts only; no clip leaves the actor.
    func setupReviewCounts(now: Date = .now, calendar: Calendar = .current) throws -> SetupReviewCounts {
        let pinned = try modelContext.fetchCount(FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.isPinned }))
        let start = calendar.date(
            byAdding: .day, value: -(UsageEvidence.windowDays - 1), to: calendar.startOfDay(for: now)
        ) ?? now
        let linkRaw = ClipboardType.url.rawValue
        var query = FetchDescriptor<ClipboardItem>(
            predicate: #Predicate { $0.typeRaw == linkRaw && $0.timestamp >= start }
        )
        query.propertiesToFetch = [\.timestamp]
        let stamps = try modelContext.fetch(query).map(\.timestamp).filter { $0 <= now }
        let days = Set(stamps.map { calendar.startOfDay(for: $0) }).count
        return SetupReviewCounts(pinned: pinned, linksCopied: SetupFacts.Count(total: stamps.count, days: days))
    }
}
