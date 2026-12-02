// SPDX-License-Identifier: MIT
import Foundation

/// One thing Pesto learned from a person's choice about a clip, on this device only (ADR 0090). A site rule is keyed by
/// the exact host; a text rule by the clip's keyed content hash, never the text.
public struct LearnedSensitivityRule: Codable, Sendable, Hashable, Identifiable {
    public enum Kind: String, Codable, Sendable, CaseIterable {
        /// Links and pictures from this host are covered.
        case coverHost
        /// The address words no longer flag this host (the built-in list and host stems still do).
        case showHost
        /// This exact text is masked.
        case secretValue
        /// The scan's three heuristics skip this exact text.
        case notSecretValue

        public var isAboutSite: Bool {
            self == .coverHost || self == .showHost
        }

        public var hides: Bool {
            self == .coverHost || self == .secretValue
        }
    }

    public let kind: Kind
    public let key: String
    public let learnedAt: Date
    /// The app the teaching clip came from, shown in Settings so a text rule can be recognised without its content.
    public let sourceAppName: String?

    public var id: String {
        "\(kind.rawValue):\(key)"
    }

    /// A site and a text share no key, and the two rules about one key contradict each other: the newer one stands.
    var family: String {
        (kind.isAboutSite ? "site:" : "text:") + key
    }

    public init(kind: Kind, key: String, learnedAt: Date, sourceAppName: String? = nil) {
        self.kind = kind
        self.key = key
        self.learnedAt = learnedAt
        self.sourceAppName = sourceAppName
    }
}

/// What one choice changed in the rules, kept with its Undo step so undoing the choice forgets what it taught.
public struct LearnedRuleChange: Sendable, Equatable {
    public var added: [LearnedSensitivityRule]
    public var removed: [LearnedSensitivityRule]

    public static let none = LearnedRuleChange(added: [], removed: [])

    public init(added: [LearnedSensitivityRule], removed: [LearnedSensitivityRule]) {
        self.added = added
        self.removed = removed
    }

    public var isEmpty: Bool {
        added.isEmpty && removed.isEmpty
    }

    public var inverted: LearnedRuleChange {
        LearnedRuleChange(added: removed, removed: added)
    }
}

/// The rules as one immutable value, read once per copy: every question is a set lookup.
public struct LearnedSensitivityRules: Sendable, Equatable, Codable {
    /// Past this the oldest learned is forgotten; a match never writes, so the order is the order of learning.
    public static let maxCount = 500
    public static let empty = LearnedSensitivityRules()

    /// Oldest first.
    public let all: [LearnedSensitivityRule]
    private let keys: [LearnedSensitivityRule.Kind: Set<String>]

    public init(_ rules: [LearnedSensitivityRule] = []) {
        var newest: [String: LearnedSensitivityRule] = [:]
        for rule in rules.sorted(by: { $0.learnedAt < $1.learnedAt }) {
            newest[rule.family] = rule
        }
        let kept = newest.values
            .sorted { ($0.learnedAt, $0.id) < ($1.learnedAt, $1.id) }
            .suffix(Self.maxCount)
        all = Array(kept)
        keys = Dictionary(grouping: kept, by: \.kind).mapValues { Set($0.map(\.key)) }
    }

    public var isEmpty: Bool {
        all.isEmpty
    }

    public func contains(_ kind: LearnedSensitivityRule.Kind, _ key: String) -> Bool {
        keys[kind]?.contains(key) ?? false
    }

    public func rules(about key: String, sites: Bool) -> [LearnedSensitivityRule] {
        all.filter { $0.key == key && $0.kind.isAboutSite == sites }
    }

    public func applying(_ change: LearnedRuleChange) -> LearnedSensitivityRules {
        let removedIDs = Set(change.removed.map(\.id))
        return LearnedSensitivityRules(all.filter { !removedIDs.contains($0.id) } + change.added)
    }

    public func forgetting(ids: Set<String>) -> LearnedSensitivityRules {
        LearnedSensitivityRules(all.filter { !ids.contains($0.id) })
    }

    /// A rule of a kind this version does not know (one a later version adds) is dropped, never the whole file.
    private struct StoredRule: Decodable {
        let rule: LearnedSensitivityRule?

        init(from decoder: any Decoder) throws {
            rule = try? LearnedSensitivityRule(from: decoder)
        }
    }

    private enum CodingKeys: String, CodingKey { case rules }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(container.decode([StoredRule].self, forKey: .rules).compactMap(\.rule))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(all, forKey: .rules)
    }
}
