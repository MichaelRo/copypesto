// SPDX-License-Identifier: MIT
import Foundation
import PestoCore

/// The ids the grid draws, worked out when one of the things that decide them changes, never in a view's body: a
/// focus move or the minute tick draws the cards again and lists nothing.
@MainActor
enum LibraryListing {
    struct Key: Equatable {
        var revision: Int
        var query: String
        var filter: LibraryFilter
        var isSearching: Bool
        var orderVersion: Int
        var textEdits: Int
        var byMeaning: [UUID]
        var hidesSensitive: Bool
        var smartRule: Data?
        var collectionLock: CollectionLock = .none
    }

    struct Result: Equatable {
        var ids: [UUID]
        var animates: Bool
        var indexByID: [UUID: Int]

        init(ids: [UUID], animates: Bool, indexByID: [UUID: Int]? = nil) {
            self.ids = ids
            self.animates = animates
            self.indexByID = indexByID
                ?? Dictionary(ids.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        }
    }

    static func list(
        _ key: Key, in store: HistoryStore, order: GridOrder,
        smartRuleSet: PredicateRuleSet? = nil, smartRule: ((UUID) -> Bool)?, now: Date = .now
    )
    -> Result {
        let kinds = key.isSearching ? key.filter.kinds : []
        let window = key.isSearching ? key.filter.dateWindow(now: now) : (cutoff: nil, before: nil)
        let sourceBundleID = key.isSearching ? key.filter.sourceBundleID : nil
        let sensitive = key.isSearching && key.filter.sensitiveOnly
        let remote = key.isSearching && key.filter.otherDevicesOnly
        let hasSmart = smartRuleSet != nil || smartRule != nil
        func ids(query: String) -> [UUID]? {
            let criteria = key.filter.scope.criteria(
                query: query, kinds: kinds, hasSmartRule: hasSmart, hidesSensitive: key.hidesSensitive,
                dateCutoff: window.cutoff, dateBefore: window.before, sourceBundleID: sourceBundleID,
                sensitiveOnly: sensitive, otherDevicesOnly: remote, now: now, collectionLock: key.collectionLock
            )
            return store.matching(criteria, smartRuleSet: smartRuleSet, smartCollection: smartRule)
        }
        guard let matches = ids(query: key.query) else { return Result(ids: [], animates: false) }
        let kindNames = kinds.map(\.rawValue).sorted().joined(separator: ",")
        let bounds = "\(window.cutoff != nil)|\(window.before != nil)"
        let context =
            "\(key.filter.scope)|\(key.query)|\(kindNames)|\(bounds)|\(sourceBundleID ?? "")|\(sensitive)|\(remote)"
        let arranged: [UUID]
        if case .collection = key.filter.scope, smartRule == nil {
            order.resort()
            arranged = matches
        } else {
            arranged = order.arrange(matches, context: context)
        }
        var result = arranged
        if !key.byMeaning.isEmpty, SemanticSearch.asksForMeaning(key.query), let allowed = ids(query: "") {
            result = SemanticSearch.merged(
                textMatches: arranged, byMeaning: key.byMeaning, allowed: Set(allowed)
            )
        }
        return Result(ids: result, animates: order.shouldAnimate(to: result))
    }
}
