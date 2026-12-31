// SPDX-License-Identifier: MIT
import Foundation

public extension HistoryIndex {
    /// Returns a fast row-level matcher for `ruleSet` when every rule can be decided strictly from `HistoryRow`
    /// fields (avoiding SwiftData `ClipboardItem` faults and AES-GCM decrypt storms on 5,000-clip collection
    /// switches, P0-4). Returns `nil` for custom rules needing fields absent from `HistoryRow` (arbitrary
    /// `previewText` patterns other than `"{{”`, `sourceAppName`, `sensitivity`, or unhydrated `contentShape`).
    func rowMatcher(for ruleSet: PredicateRuleSet) -> ((HistoryRow) -> Bool)? {
        guard canEvaluateOnRow(ruleSet) else { return nil }
        return { row in
            self.evaluate(ruleSet, against: row, now: Date.now)
        }
    }

    private func rowMatcher(for ruleSet: PredicateRuleSet, now: Date) -> ((HistoryRow) -> Bool)? {
        guard canEvaluateOnRow(ruleSet) else { return nil }
        return { row in
            self.evaluate(ruleSet, against: row, now: now)
        }
    }

    /// Filters row IDs matching `criteria` and an optional `PredicateRuleSet`, running row-only smart collections
    /// directly on `HistoryRow` and falling back to `fallback(id)` only for predicates requiring full `ClipboardItem`.
    func matching(
        _ criteria: HistoryCriteria,
        smartRuleSet: PredicateRuleSet?,
        fallback: ((UUID) -> Bool)? = nil
    )
    -> [UUID] {
        guard let smartRuleSet else {
            return matching(criteria, smartCollection: fallback)
        }
        if let fastMatcher = rowMatcher(for: smartRuleSet, now: criteria.now ?? Date.now) {
            return matching(criteria, smartRowPredicate: fastMatcher)
        }
        return matching(criteria, smartCollection: fallback)
    }

    private func canEvaluateOnRow(_ ruleSet: PredicateRuleSet) -> Bool {
        for group in ruleSet.groups {
            for rule in group.rules {
                switch rule.field {
                case .type, .sourceBundleID, .detectedLanguage, .tags, .isPinned, .isRemote, .isMarked, .mark,
                     .timestamp:
                    continue
                case .contentShape:
                    if !canEvaluateContentShapeRule(rule) { return false }
                case .previewText:
                    // Exact parity for the built-in Snippets rule (`previewText contains "{{"`).
                    guard hasSearchText, rule.op == .contains, rule.value.stringValue == "{{" else { return false }
                case .sourceAppName, .sensitivity:
                    return false
                }
            }
        }
        return true
    }

    private func canEvaluateContentShapeRule(_ rule: PredicateRule) -> Bool {
        let target = (rule.value.stringValue ?? "").lowercased()
        let isExact = rule.op == .equals || rule.op == .notEquals
        let needsImageAnimation = !isExact || target == "gif" || target == "image"
        let needsPreviewText = !isExact || target == "curl" || target == "text" || target == "code"
        if needsPreviewText, !hasSearchText { return false }
        for row in rows {
            let code = row.contentShapeCode
            if code == HistoryRow.ContentShapeCode.unknown.rawValue, needsPreviewText { return false }
            if code == HistoryRow.ContentShapeCode.imageUnknown.rawValue, needsImageAnimation { return false }
        }
        return true
    }

    private func evaluate(_ ruleSet: PredicateRuleSet, against row: HistoryRow, now: Date) -> Bool {
        guard !ruleSet.groups.isEmpty else { return true }
        let evalGroup: (PredicateRuleSet.Group) -> Bool = { group in
            guard !group.rules.isEmpty else { return group.combinator == .and }
            return group.combinator == .and
                ? group.rules.allSatisfy { self.evaluateRule($0, against: row, now: now) }
                : group.rules.contains { self.evaluateRule($0, against: row, now: now) }
        }
        return ruleSet.combinator == .and
            ? ruleSet.groups.allSatisfy(evalGroup)
            : ruleSet.groups.contains(where: evalGroup)
    }

    private func evaluateRule(_ rule: PredicateRule, against row: HistoryRow, now: Date) -> Bool {
        switch rule.field {
        case .type:
            return stringOp(rule.op, lhs: row.typeRawString, rhs: rule.value.stringValue ?? "")
        case .sourceBundleID:
            let bundle = bundleIDs[Int(row.bundleIDIndex)]
            return stringOp(rule.op, lhs: bundle, rhs: rule.value.stringValue ?? "")
        case .detectedLanguage:
            let lang = languages[Int(row.languageIndex)]
            return stringOp(rule.op, lhs: lang, rhs: rule.value.stringValue ?? "")
        case .tags:
            let val = rule.value.stringValue ?? ""
            let tags = row.flags.contains(.syntheticSnippetsTag)
                ? row.tagsLowercased.dropLast()
                : row.tagsLowercased[...]
            return tags.contains { stringOp(rule.op, lhs: $0, rhs: val) }
        case .isPinned:
            return rule.op == .isTrue ? row.isPinned : !row.isPinned
        case .isRemote:
            return rule.op == .isTrue ? row.isRemote : !row.isRemote
        case .isMarked:
            let marked = row.mark != nil
            return rule.op == .isTrue ? marked : !marked
        case .mark:
            let same = row.mark?.rawValue == rule.value.stringValue
            return rule.op == .equals ? same : !same
        case .timestamp:
            let secs = Double(rule.value.intValue ?? 0)
            let cutoff = now.addingTimeInterval(-secs)
            return rule.op == .olderThanSeconds ? row.timestamp < cutoff : row.timestamp >= cutoff
        case .contentShape:
            let shape = HistoryRow.ContentShapeCode(rawValue: row.contentShapeCode)?.token ?? "text"
            return stringOp(rule.op, lhs: shape, rhs: rule.value.stringValue ?? "")
        case .previewText:
            return row.containsDoubleBrace
        case .sourceAppName, .sensitivity:
            return false
        }
    }

    private func stringOp(_ op: PredicateRule.Operator, lhs: String, rhs: String) -> Bool {
        switch op {
        case .equals: lhs.localizedCaseInsensitiveCompare(rhs) == .orderedSame
        case .notEquals: lhs.localizedCaseInsensitiveCompare(rhs) != .orderedSame
        case .contains: lhs.localizedCaseInsensitiveContains(rhs)
        case .beginsWith: lhs.lowercased().hasPrefix(rhs.lowercased())
        case .endsWith: lhs.lowercased().hasSuffix(rhs.lowercased())
        default: false
        }
    }
}
