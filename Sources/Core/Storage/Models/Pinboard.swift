// SPDX-License-Identifier: MIT
import Foundation
import SwiftData
import Synchronization

/// User-curated organizational container — shown as a **Collection** in the UI.
///
/// The SwiftData entity name is kept as `Pinboard` (historical) so existing local
/// stores load without migration. New code may use the
/// `ClipCollection` typealias for clarity. See ADR 0007 for the naming rationale.
///
/// Static collections are referenced by `ClipboardItem.collectionID` (scalar FK).
/// Smart collections compute membership at query time via `smartPredicateData`.
@Model
public final class Pinboard {
    @Attribute(.unique) public var id: UUID
    public var name: String
    /// SF Symbol name, e.g. "link", "doc.text", "swift".
    public var symbolName: String
    /// Hex color "#RRGGBB" — drives the card's collection accent dot.
    public var colorHex: String
    public var sortOrder: Int

    public var isSmart: Bool
    /// Archived NSPredicate (or our typed `PredicateRule` envelope). Compiled at query time.
    public var smartPredicateData: Data?

    /// Schema version of the smart predicate, so a v2 sync layer can ignore unknowns.
    public var schemaVersion: Int

    /// Bundle ID of the app that auto-selects this collection when it becomes frontmost.
    /// Nil means no workspace trigger (default). Only one collection should claim a given bundle ID.
    public var triggerBundleID: String?

    /// Sync (ADR 0017); see `ClipboardItem.changeClock`.
    public var changeClock: String?
    public var syncOrigin: String?
    public var syncFingerprint: String?
    public var syncDirty: Bool?

    public init(
        id: UUID = UUID(),
        name: String,
        symbolName: String,
        colorHex: String,
        sortOrder: Int,
        isSmart: Bool = false,
        smartPredicateData: Data? = nil,
        schemaVersion: Int = 1,
        triggerBundleID: String? = nil
    ) {
        self.id = id
        self.name = name
        self.symbolName = symbolName
        self.colorHex = colorHex
        self.sortOrder = sortOrder
        self.isSmart = isSmart
        self.smartPredicateData = smartPredicateData
        self.schemaVersion = schemaVersion
        self.triggerBundleID = triggerBundleID
    }
}

/// User-facing alias. New code may refer to a collection as `ClipCollection` — the
/// canonical `Pinboard` name is retained only for SwiftData entity-name continuity.
public typealias ClipCollection = Pinboard

public extension Pinboard {
    private enum CachedRule {
        case valid(PredicateRuleSet)
        case invalid

        var value: PredicateRuleSet? {
            if case let .valid(ruleSet) = self { ruleSet } else { nil }
        }
    }

    private static let compiledRuleCache = Mutex<[Data: CachedRule]>([:])
    private static let maxCachedRuleBytes = 65_536

    static func clearCompiledRuleCache() {
        compiledRuleCache.withLock { $0.removeAll() }
    }

    /// Decodes and validates a stored smart-collection rule blob, returning `nil` if missing, corrupt, or written by a
    /// newer schema this version cannot compile. Results are cached by raw bytes so scrolling and scope switches never
    /// re-decode JSON on the main actor.
    static func compiledRuleSet(from data: Data?) -> PredicateRuleSet? {
        guard let data else { return nil }
        if data.count <= maxCachedRuleBytes, let cached = compiledRuleCache.withLock({ $0[data] }) {
            return cached.value
        }
        let decoded: CachedRule = if let ruleSet = try? SmartCollectionPredicate.decodeRuleSet(data),
                                     SmartCollectionPredicate.canCompileRuleSet(ruleSet)
        {
            .valid(ruleSet)
        } else {
            .invalid
        }
        if data.count <= maxCachedRuleBytes {
            compiledRuleCache.withLock { cache in
                if cache.count >= 64 { cache.removeAll(keepingCapacity: true) }
                cache[data] = decoded
            }
        }
        return decoded.value
    }

    /// Decoded and validated rule set for a smart collection, or `nil` for a static collection or rules written by a
    /// newer schema this version cannot read or compile.
    var compiledRuleSet: PredicateRuleSet? {
        guard isSmart else { return nil }
        return Self.compiledRuleSet(from: smartPredicateData)
    }

    /// True when this is a smart collection whose stored rules cannot be read or compiled by this version of Pesto.
    var hasUnreadableSmartRules: Bool {
        isSmart && smartPredicateData != nil && compiledRuleSet == nil
    }

    var isSnippetsSmartCollection: Bool {
        guard isSmart else { return false }
        return compiledRuleSet == PredicateRuleSet.snippets
    }
}

/// Decides what `smartPredicateData` a collection editor saves so rules from a newer Pesto version are never
/// silently replaced with a default starter rule when the person only edits name, icon, or color.
public enum SmartCollectionSavePolicy {
    public static func predicateData(
        isSmart: Bool,
        preservingUnreadableData preservedData: Data?,
        editedRuleSet: PredicateRuleSet
    )
    -> Data? {
        guard isSmart else { return nil }
        if let preservedData { return preservedData }
        return try? SmartCollectionPredicate.encodeRuleSet(editedRuleSet)
    }
}
