// SPDX-License-Identifier: MIT
import Foundation

/// A versioned multi-group predicate. Groups are combined with `combinator` (AND/OR);
/// within each group, rules are combined with the group's own combinator.
///
/// v1 wire format (a bare `PredicateRule`) migrates on decode via `SmartCollectionPredicate`.
public struct PredicateRuleSet: Codable, Sendable, Equatable {
    public enum Combinator: String, Codable, Sendable { case and, or }

    public struct Group: Codable, Sendable, Equatable {
        public var combinator: Combinator
        public var rules: [PredicateRule]

        public init(combinator: Combinator, rules: [PredicateRule]) {
            self.combinator = combinator
            self.rules = rules
        }
    }

    public var schemaVersion: Int = 2
    public var combinator: Combinator
    public var groups: [Group]

    public static let snippetsCollectionID = UUID(uuid: (
        0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00, 0x53, 0x4E, 0x49, 0x50
    ))

    public static let snippets = PredicateRuleSet(
        combinator: .and,
        groups: [Group(
            combinator: .and,
            rules: [
                PredicateRule(field: .isPinned, op: .isTrue, value: .none),
                PredicateRule(field: .previewText, op: .contains, value: .string("{{"))
            ]
        )]
    )

    public init(combinator: Combinator, groups: [Group]) {
        self.combinator = combinator
        self.groups = groups
    }

    // MARK: - Evaluation

    public func matches<T: PredicateEvaluatable>(_ item: T) -> Bool {
        guard !groups.isEmpty else { return true }
        let evalGroup: (Group) -> Bool = { group in
            guard !group.rules.isEmpty else { return group.combinator == .and }
            if group.combinator == .and {
                // Evaluate cheap flag/type/metadata rules before previewText/contentShape to avoid decrypt storms.
                for rule in group.rules where !Self.isExpensiveRule(rule) {
                    if !Self.evaluateRule(rule, against: item) { return false }
                }
                for rule in group.rules where Self.isExpensiveRule(rule) {
                    if !Self.evaluateRule(rule, against: item) { return false }
                }
                return true
            }
            for rule in group.rules where !Self.isExpensiveRule(rule) {
                if Self.evaluateRule(rule, against: item) { return true }
            }
            for rule in group.rules where Self.isExpensiveRule(rule) {
                if Self.evaluateRule(rule, against: item) { return true }
            }
            return false
        }
        return combinator == .and
            ? groups.allSatisfy(evalGroup)
            : groups.contains(where: evalGroup)
    }

    private static func isExpensiveRule(_ rule: PredicateRule) -> Bool {
        rule.field == .previewText || rule.field == .contentShape
    }

    // MARK: - Rule evaluation

    private static func evaluateRule<T: PredicateEvaluatable>(_ rule: PredicateRule, against item: T) -> Bool {
        switch rule.field {
        case .type:
            return stringOp(rule.op, lhs: item.typeRaw, rhs: rule.value.stringValue ?? "")
        case .sourceBundleID:
            return stringOp(rule.op, lhs: item.sourceBundleID ?? "", rhs: rule.value.stringValue ?? "")
        case .sourceAppName:
            return stringOp(rule.op, lhs: item.sourceAppName ?? "", rhs: rule.value.stringValue ?? "")
        case .previewText:
            return stringOp(rule.op, lhs: item.displayPreviewText, rhs: rule.value.stringValue ?? "")
        case .detectedLanguage:
            return stringOp(rule.op, lhs: item.detectedLanguage ?? "", rhs: rule.value.stringValue ?? "")
        case .sensitivity:
            return stringOp(rule.op, lhs: item.sensitivityRaw ?? "", rhs: rule.value.stringValue ?? "")
        case .tags:
            let val = rule.value.stringValue ?? ""
            return item.tags.contains { stringOp(rule.op, lhs: $0, rhs: val) }
        case .isPinned, .isRemote, .isMarked:
            return rule.op == .isTrue ? flag(rule.field, of: item) : !flag(rule.field, of: item)
        case .mark:
            let isSame = item.mark?.rawValue == rule.value.stringValue
            return rule.op == .equals ? isSame : !isSame
        case .timestamp:
            let secs = Double(rule.value.intValue ?? 0)
            let cutoff = Date.now.addingTimeInterval(-secs)
            return rule.op == .olderThanSeconds ? item.timestamp < cutoff : item.timestamp >= cutoff
        case .contentShape:
            return matchContentShape(op: rule.op, item: item, rhs: rule.value.stringValue ?? "")
        }
    }

    private static func flag<T: PredicateEvaluatable>(_ field: PredicateRule.Field, of item: T) -> Bool {
        switch field {
        case .isPinned: item.isPinned
        case .isRemote: item.isRemote
        case .isMarked: item.mark != nil
        default: false
        }
    }

    /// Evaluates `.contentShape` without faulting `item.blob` (`mimeType`) for non-image/non-gif queries and without
    /// decrypting `displayPreviewText` (avoiding `PreviewTextCache` FIFO thrashing) when `typeRaw` + `detectedLanguage`
    /// already decide the answer.
    private static func matchContentShape<T: PredicateEvaluatable>(
        op: PredicateRule.Operator, item: T, rhs: String
    )
    -> Bool {
        if op == .equals || op == .notEquals {
            let target = rhs.lowercased()
            let knownMatch: Bool? = switch item.typeRaw {
            case "url": target == "link"
            case "color": target == "color"
            case "file": target == "file"
            case "image":
                if target != "gif", target != "image" {
                    false
                } else {
                    nil
                }
            default:
                if let lang = item.detectedLanguage, !lang.isEmpty, lang != ClipboardType.markdownLanguage {
                    if lang == "shell", target == "curl" || target == "code" {
                        nil
                    } else {
                        (lang == "json" ? "json" : "code") == target
                    }
                } else if target != "curl", target != "text" {
                    false
                } else {
                    nil
                }
            }
            if let knownMatch {
                return op == .equals ? knownMatch : !knownMatch
            }
        }
        return stringOp(op, lhs: contentShape(of: item), rhs: rhs)
    }

    /// Derives a content-shape token from the item without new stored columns.
    private static func contentShape<T: PredicateEvaluatable>(of item: T) -> String {
        switch item.typeRaw {
        case "url": return "link"
        case "color": return "color"
        case "file": return "file"
        case "image":
            if let known = item.knownIsAnimated { return known ? "gif" : "image" }
            let mime = item.mimeType ?? ""
            if mime == "com.compuserve.gif" || mime == "public.gif" { return "gif" }
            return "image"
        default:
            if let lang = item.detectedLanguage, !lang.isEmpty, lang != ClipboardType.markdownLanguage {
                if lang == "json" { return "json" }
                if lang == "shell", isCurlPreview(item.displayPreviewText) { return "curl" }
                return "code"
            }
            if isCurlPreview(item.displayPreviewText) { return "curl" }
            return "text"
        }
    }

    private static func isCurlPreview(_ preview: String) -> Bool {
        var trimmed = preview.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("`"), trimmed.hasSuffix("`"), trimmed.count >= 4 {
            trimmed = String(trimmed.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces)
        }
        for prompt in ["$ ", "% ", "\u{276F} "] where trimmed.hasPrefix(prompt) {
            trimmed = String(trimmed.dropFirst(prompt.count)).trimmingCharacters(in: .whitespaces)
            break
        }
        return trimmed.lowercased().hasPrefix("curl ")
    }

    private static func stringOp(_ op: PredicateRule.Operator, lhs: String, rhs: String) -> Bool {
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
