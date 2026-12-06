// SPDX-License-Identifier: MIT
import Foundation
import SwiftData

/// What the shelf asks of the history: the scope (hidden clips, app chips, collection), the typed text, and the
/// search-bar chips, which apply only while a search is open.
public struct HistoryCriteria: Sendable {
    public var hidesSensitive: Bool
    public var appBundleIDs: Set<String>
    public var collectionID: UUID?
    public var searchActive: Bool
    public var types: Set<String>
    public var sources: Set<String>
    public var dateCutoff: Date?
    public var dateBefore: Date?
    public var sensitiveOnly: Bool
    public var remoteOnly: Bool
    /// The library's Pinned scope: unlike the chips, it applies whether or not a search is open.
    public var pinnedOnly: Bool
    public var query: String
    public var now: Date?
    /// Locked collections (ADR 0081): their clips only on their own opened chip.
    public var collectionLock: CollectionLock

    public init(
        hidesSensitive: Bool = false,
        appBundleIDs: Set<String> = [],
        collectionID: UUID? = nil,
        searchActive: Bool = false,
        types: Set<String> = [],
        sources: Set<String> = [],
        dateCutoff: Date? = nil,
        dateBefore: Date? = nil,
        sensitiveOnly: Bool = false,
        remoteOnly: Bool = false,
        pinnedOnly: Bool = false,
        query: String = "",
        now: Date? = nil,
        collectionLock: CollectionLock = .none
    ) {
        self.hidesSensitive = hidesSensitive
        self.appBundleIDs = appBundleIDs
        self.collectionID = collectionID
        self.searchActive = searchActive
        self.types = types
        self.sources = sources
        self.dateCutoff = dateCutoff
        self.dateBefore = dateBefore
        self.sensitiveOnly = sensitiveOnly
        self.remoteOnly = remoteOnly
        self.pinnedOnly = pinnedOnly
        self.query = query
        self.now = now
        self.collectionLock = collectionLock
    }
}

/// One clip reduced to plain values, so filtering the history for a keystroke reads no SwiftData property at all: a
/// `@Model` getter costs about 0.65 µs, and the shelf used to make some twenty per clip per keystroke.
public struct HistoryRow: Sendable {
    public let id: UUID
    public let modelID: PersistentIdentifier
    let timestamp: Date
    public let copiedAt: Date
    let typeRaw: String
    let sourceBundleID: String?
    let isNSFW: Bool
    let isSecret: Bool
    let isRemote: Bool
    let isPinned: Bool
    let isTemplate: Bool
    let expiresAt: Date?
    let collectionID: UUID?
    public let collectionOrder: Int?
    let tagsLowercased: [String]
    let mark: ClipMark?
    let languageLowercased: String?

    func hasSameFilterScope(as other: HistoryRow) -> Bool {
        typeRaw == other.typeRaw
            && sourceBundleID == other.sourceBundleID
            && isNSFW == other.isNSFW
            && isSecret == other.isSecret
            && isRemote == other.isRemote
            && isPinned == other.isPinned
            && isTemplate == other.isTemplate
            && expiresAt == other.expiresAt
            && collectionID == other.collectionID
            && tagsLowercased == other.tagsLowercased
            && mark == other.mark
    }

    /// The preview, title, note, tags and a link's page title and site name, each folded for case and accents and
    /// separated by `separator`.
    var haystack: [UInt8]

    static let separator: UInt8 = 0x01

    public init(_ item: ClipboardItem, includingText: Bool = true) {
        id = item.id
        modelID = item.persistentModelID
        let ts = item.timestamp
        timestamp = ts
        typeRaw = item.typeRaw
        sourceBundleID = item.sourceBundleID
        isNSFW = item.isNSFW
        isSecret = item.sensitivityRaw != nil
        isRemote = item.isRemote
        isPinned = item.isPinned
        expiresAt = item.expiresAt
        collectionID = item.collectionID
        let metadata = item.metadata
        copiedAt = metadata.copiedAt ?? ts
        collectionOrder = metadata.collectionOrder
        mark = metadata.mark
        let tags = metadata.tags
        let isTemplate = item.isTemplate
        self.isTemplate = isTemplate
        var loweredTags = tags.map { $0.lowercased() }
        if isTemplate, !loweredTags.contains("snippets") {
            loweredTags.append("snippets")
        }
        tagsLowercased = loweredTags
        languageLowercased = item.detectedLanguage?.lowercased()
        guard includingText else {
            haystack = []
            return
        }
        var parts = [item.searchableGridPreview]
        parts.append(metadata.customTitle.map(SearchMatching.fold) ?? "")
        parts.append(metadata.userNote.map(SearchMatching.fold) ?? "")
        parts.append(contentsOf: tags.map(SearchMatching.fold))
        parts.append(metadata.ogTitle.map(SearchMatching.fold) ?? "")
        parts.append(metadata.ogSiteName.map(SearchMatching.fold) ?? "")
        if isTemplate {
            parts.append("snippets")
        }
        var bytes: [UInt8] = []
        for (position, part) in parts.enumerated() {
            if position > 0 { bytes.append(Self.separator) }
            bytes.append(contentsOf: part.utf8)
        }
        haystack = bytes
    }

    func contains(_ needle: [UInt8]) -> Bool {
        guard !haystack.isEmpty, !needle.isEmpty, needle.count <= haystack.count else { return false }
        return haystack.withUnsafeBytes { hay in
            needle.withUnsafeBytes { memmem(hay.baseAddress, hay.count, $0.baseAddress, $0.count) != nil }
        }
    }
}

/// The history as rows, newest first, kept up to date from what each save changed. It holds the decrypted, folded text
/// of every clip, so it is dropped with `PreviewTextCache` whenever the history locks or is cleared.
public struct HistoryIndex: Sendable {
    public private(set) var rows: [HistoryRow]
    public private(set) var hasSearchText: Bool

    public init(items: [ClipboardItem]) {
        rows = items.map { HistoryRow($0) }
        rows.sort { $0.timestamp > $1.timestamp }
        hasSearchText = true
    }

    public init(rows: [HistoryRow]) {
        self.rows = rows.sorted { $0.timestamp > $1.timestamp }
        hasSearchText = true
    }

    public var count: Int {
        rows.count
    }

    /// Inserts a clip, or replaces the row it already has, at the place its timestamp gives it.
    @discardableResult
    public mutating func apply(upserting items: [ClipboardItem]) -> Bool {
        var filterScopeChanged = false
        for item in items {
            let row = HistoryRow(item, includingText: hasSearchText)
            if let existing = rows.firstIndex(where: { $0.modelID == row.modelID }) {
                if rows[existing].timestamp == row.timestamp {
                    if !rows[existing].hasSameFilterScope(as: row) {
                        filterScopeChanged = true
                    }
                    rows[existing] = row
                    continue
                }
                filterScopeChanged = true
                rows.remove(at: existing)
            } else {
                filterScopeChanged = true
            }
            rows.insert(row, at: insertionIndex(for: row.timestamp))
        }
        return filterScopeChanged
    }

    public mutating func apply(removing identifiers: Set<PersistentIdentifier>) {
        guard !identifiers.isEmpty else { return }
        rows.removeAll { identifiers.contains($0.modelID) }
    }

    /// Forgets the plaintext (the history locked): the rows stay, so the shelf keeps its order, but nothing matches a
    /// typed query until the text is rebuilt.
    public mutating func dropSearchText() {
        for position in rows.indices {
            rows[position].haystack = []
        }
        hasSearchText = false
    }

    public func ids() -> [UUID] {
        rows.map(\.id)
    }

    /// The ids of the clips that pass `criteria`, in the history's order. A smart collection is the caller's rule,
    /// because it reads the clip itself; it replaces the plain collection check.
    public func matching(_ criteria: HistoryCriteria, smartCollection: ((UUID) -> Bool)? = nil) -> [UUID] {
        let text = TextQuery(criteria.query)
        if text.cannotMatch { return [] }
        // A whole language name ("java") means that language alone; only a part of a name ("javas") is a prefix.
        let wholeLanguage = text.tagPrefix.map { prefix in rows.contains { $0.languageLowercased == prefix } } ?? false
        let matched = rows.filter { row in
            Self.inScope(row, criteria, smartCollection) && text.matches(row, wholeLanguage: wholeLanguage)
                && (!criteria.searchActive || Self.passesChips(row, criteria))
        }
        if criteria.collectionID != nil, smartCollection == nil {
            return CollectionOrder.sortedRows(matched).map(\.id)
        }
        return matched.map(\.id)
    }

    /// Zero-allocation check for whether any uncollected, non-template pinned clip is visible.
    public func hasUncollectedPinned(hidesSensitive: Bool) -> Bool {
        rows.contains { row in
            row.isPinned && row.collectionID == nil && !row.isTemplate && !(hidesSensitive && row.isNSFW)
        }
    }

    /// Hidden clips, the app chips and the collection.
    private static func inScope(
        _ row: HistoryRow, _ criteria: HistoryCriteria, _ smartCollection: ((UUID) -> Bool)?
    )
    -> Bool {
        if let now = criteria.now, !row.isPinned, let expiry = row.expiresAt, expiry != .distantPast, expiry <= now {
            return false
        }
        if criteria.hidesSensitive, row.isNSFW { return false }
        if criteria.pinnedOnly, !row.isPinned || row.collectionID != nil || row.isTemplate { return false }
        let apps = criteria.searchActive ? criteria.appBundleIDs.union(criteria.sources) : criteria.appBundleIDs
        if !apps.isEmpty, !(row.sourceBundleID.map(apps.contains) ?? false) {
            return false
        }
        let scope = smartCollection == nil ? criteria.collectionID : nil
        if !criteria.collectionLock.admits(collectionID: row.collectionID, in: scope) { return false }
        if let smartCollection { return smartCollection(row.id) }
        guard let collection = criteria.collectionID else { return true }
        return row.collectionID == collection
    }

    /// The search bar's chips, which apply only while a search is open.
    private static func passesChips(_ row: HistoryRow, _ criteria: HistoryCriteria) -> Bool {
        if !criteria.types.isEmpty, !criteria.types.contains(row.typeRaw) { return false }
        if let cutoff = criteria.dateCutoff, row.timestamp < cutoff { return false }
        if let before = criteria.dateBefore, row.timestamp >= before { return false }
        if criteria.sensitiveOnly, !row.isNSFW, !row.isSecret { return false }
        if criteria.remoteOnly, !row.isRemote { return false }
        return true
    }

    /// What was typed: `@prefix` asks for a tag by prefix or a language (by prefix, or exactly when it is a whole name
    /// in the history), anything else is folded text.
    private struct TextQuery {
        let isEmpty: Bool
        let tagPrefix: String?
        let needle: [UInt8]
        let cannotMatch: Bool

        init(_ raw: String) {
            let query = raw.trimmingCharacters(in: .whitespaces)
            isEmpty = query.isEmpty
            tagPrefix = query.hasPrefix("@") ? query.dropFirst().lowercased() : nil
            needle = tagPrefix == nil ? Array(SearchMatching.fold(query).utf8) : []
            cannotMatch = needle.contains(HistoryRow.separator)
        }

        func matches(_ row: HistoryRow, wholeLanguage: Bool) -> Bool {
            if isEmpty { return true }
            guard let tagPrefix else { return row.contains(needle) }
            if row.tagsLowercased.contains(where: { $0.hasPrefix(tagPrefix) }) { return true }
            guard let language = row.languageLowercased, !tagPrefix.isEmpty else { return false }
            return wholeLanguage ? language == tagPrefix : language.hasPrefix(tagPrefix)
        }
    }

    private func insertionIndex(for timestamp: Date) -> Int {
        var low = 0
        var high = rows.count
        while low < high {
            let middle = (low + high) / 2
            if rows[middle].timestamp > timestamp { low = middle + 1 } else { high = middle }
        }
        return low
    }
}

/// The clips a save inserted, updated and deleted, read from `ModelContext.didSave`. Saves also carry blobs and
/// collections; those are not history rows and are left out.
public struct HistorySaveChange: Sendable, Equatable {
    public let inserted: [PersistentIdentifier]
    public let updated: [PersistentIdentifier]
    public let deleted: [PersistentIdentifier]
    public let touchesPinboard: Bool

    private static let clipEntity = String(describing: ClipboardItem.self)
    private static let pinboardEntity = String(describing: Pinboard.self)

    public init?(userInfo: [AnyHashable: Any]?) {
        guard let userInfo,
              userInfo[ModelContext.NotificationKey.insertedIdentifiers.rawValue] != nil
              || userInfo[ModelContext.NotificationKey.updatedIdentifiers.rawValue] != nil
              || userInfo[ModelContext.NotificationKey.deletedIdentifiers.rawValue] != nil else { return nil }
        func ids(_ key: ModelContext.NotificationKey, entity: String) -> [PersistentIdentifier] {
            (userInfo[key.rawValue] as? [PersistentIdentifier] ?? []).filter { $0.entityName == entity }
        }
        inserted = ids(.insertedIdentifiers, entity: Self.clipEntity)
        updated = ids(.updatedIdentifiers, entity: Self.clipEntity)
        deleted = ids(.deletedIdentifiers, entity: Self.clipEntity)
        touchesPinboard = !ids(.insertedIdentifiers, entity: Self.pinboardEntity).isEmpty
            || !ids(.updatedIdentifiers, entity: Self.pinboardEntity).isEmpty
            || !ids(.deletedIdentifiers, entity: Self.pinboardEntity).isEmpty
    }

    public var touchesNoClip: Bool {
        inserted.isEmpty && updated.isEmpty && deleted.isEmpty
    }

    public var count: Int {
        inserted.count + updated.count + deleted.count
    }
}
