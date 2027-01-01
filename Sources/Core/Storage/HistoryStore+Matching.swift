// SPDX-License-Identifier: MIT
import Foundation
import SwiftData

extension HistoryStore {
    /// Whether Pinned has anything to show, without forcing a synchronous index build.
    public func hasPinned(hidesSensitive: Bool, collectionLock: CollectionLock) -> Bool {
        guard !isHistoryLocked() else { return false }
        if let index {
            return index.hasPinned(hidesSensitive: hidesSensitive, collectionLock: collectionLock)
        }
        let descriptor = if hidesSensitive {
            FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.isPinned && $0.isNSFW == false })
        } else {
            FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.isPinned })
        }
        guard let pinned = try? context.fetch(descriptor) else { return false }
        return pinned.contains { clip in
            !clip.isTemplate && collectionLock.admits(collectionID: clip.collectionID, in: nil)
        }
    }

    /// Evaluates `criteria` without stalling `@MainActor` on a synchronous full-history `HistoryIndex` build when no
    /// text query is active (P1-5). Once `index` is ready — or whenever the user actually types a search query — it
    /// delegates directly to `HistoryIndex.matching`.
    public func matching(
        _ criteria: HistoryCriteria,
        smartRuleSet: PredicateRuleSet? = nil,
        smartCollection: ((UUID) -> Bool)? = nil
    )
    -> [UUID]? {
        guard !isHistoryLocked() else { return nil }
        let trimmedQuery = criteria.query.trimmingCharacters(in: .whitespaces)
        if let index {
            if !trimmedQuery.isEmpty, !index.hasSearchText {
                return searchIndex()?.matching(criteria, smartRuleSet: smartRuleSet, fallback: smartCollection)
            }
            return index.matching(criteria, smartRuleSet: smartRuleSet, fallback: smartCollection)
        }
        guard trimmedQuery.isEmpty else {
            return searchIndex()?.matching(criteria, smartRuleSet: smartRuleSet, fallback: smartCollection)
        }
        guard fetchCount > 0 else { return nil }
        return filterItemsWithoutSearchText(criteria, smartCollection: smartCollection)
    }

    private func filterItemsWithoutSearchText(
        _ criteria: HistoryCriteria,
        smartCollection: ((UUID) -> Bool)?
    )
    -> [UUID] {
        let isPlainCollection = criteria.collectionID != nil && smartCollection == nil
        var matched: [ClipboardItem] = []
        matched.reserveCapacity(isPlainCollection ? min(items.count, 128) : items.count)
        for item in items where !item.isDeleted {
            guard matchesScope(item, criteria: criteria, smartCollection: smartCollection) else { continue }
            if criteria.searchActive, !matchesSearchFilters(item, criteria: criteria) { continue }
            matched.append(item)
        }
        return isPlainCollection ? CollectionOrder.sorted(matched).map(\.id) : matched.map(\.id)
    }

    private func matchesScope(
        _ item: ClipboardItem,
        criteria: HistoryCriteria,
        smartCollection: ((UUID) -> Bool)?
    )
    -> Bool {
        let isPlainCollection = criteria.collectionID != nil && smartCollection == nil
        let lockScope = isPlainCollection ? criteria.collectionID : nil
        if let now = criteria.now, !item.isPinned, let expiry = item.expiresAt, expiry != .distantPast, expiry <= now {
            return false
        }
        if criteria.hidesSensitive, item.isNSFW { return false }
        if !criteria.collectionLock.admits(collectionID: item.collectionID, in: lockScope) { return false }
        if criteria.pinnedOnly, !item.isPinned || item.isTemplate { return false }
        let apps = criteria.searchActive ? criteria.appBundleIDs.union(criteria.sources) : criteria.appBundleIDs
        if !apps.isEmpty {
            guard let bundleID = item.sourceBundleID, apps.contains(bundleID) else { return false }
        }
        if isPlainCollection, item.collectionID != criteria.collectionID { return false }
        if let smartCollection, !smartCollection(item.id) { return false }
        return true
    }

    private func matchesSearchFilters(_ item: ClipboardItem, criteria: HistoryCriteria) -> Bool {
        if !criteria.types.isEmpty, !criteria.types.contains(item.typeRaw) { return false }
        if let cutoff = criteria.dateCutoff, item.timestamp < cutoff { return false }
        if let before = criteria.dateBefore, item.timestamp >= before { return false }
        if criteria.sensitiveOnly, item.sensitivityRaw == nil, !item.isNSFW { return false }
        if criteria.remoteOnly, !item.isRemote { return false }
        return true
    }
}
