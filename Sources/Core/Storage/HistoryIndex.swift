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
    /// Locked collections (ADR 0003): their clips only on their own opened chip.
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
    let sourceBundleIDLowercased: String?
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
        sourceBundleIDLowercased = item.sourceBundleID?.lowercased()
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
        if !isSecret, !isNSFW, metadata.alwaysCovered != true {
            for label in Self.searchableCardLabels(typeRaw: typeRaw, text: item.cardText) {
                parts.append(SearchMatching.fold(label))
            }
        }
        var bytes: [UInt8] = []
        for (position, part) in parts.enumerated() {
            if position > 0 { bytes.append(Self.separator) }
            bytes.append(contentsOf: part.utf8)
        }
        haystack = bytes
    }

    /// Synthesized display labels rendered on a non-secret card face (symbol name like "Em Dash", tracking carrier
    /// like "UPS", or smart link provider like "YouTube" / "WhatsApp") so typing any word shown on the card finds it.
    private static func searchableCardLabels(typeRaw: String, text: String) -> [String] {
        guard let type = ClipboardType(rawValue: typeRaw) else { return [] }
        switch type {
        case .text:
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, trimmed.utf8.count <= 240 else { return [] }
            if let glyph = GlyphSpecimen.parse(trimmed), case let .symbol(_, name) = glyph, let name {
                return [name]
            }
            if let entity = EntityCardSpecimen.parseInstant(trimmed), case let .tracking(carrier, _, _) = entity {
                return [carrier]
            }
            return []
        case .url:
            guard let display = LinkDisplay.parse(text) else { return [] }
            let shape = CardSpecimen.linkShape(host: display.host, path: display.rest)
            return shape.searchableProvider.map { [$0] } ?? []
        default:
            return []
        }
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
    private var languageCounts: [String: Int] = [:]

    public init(items: [ClipboardItem]) {
        rows = items.map { HistoryRow($0) }
        rows.sort { $0.timestamp > $1.timestamp }
        hasSearchText = true
        rebuildLanguageCounts()
    }

    public init(rows: [HistoryRow]) {
        self.rows = rows.sorted { $0.timestamp > $1.timestamp }
        hasSearchText = true
        rebuildLanguageCounts()
    }

    private mutating func rebuildLanguageCounts() {
        languageCounts.removeAll(keepingCapacity: true)
        for row in rows {
            if let lang = row.languageLowercased {
                languageCounts[lang, default: 0] += 1
            }
        }
    }

    private mutating func addLanguage(_ lang: String?) {
        guard let lang else { return }
        languageCounts[lang, default: 0] += 1
    }

    private mutating func removeLanguage(_ lang: String?) {
        guard let lang, let current = languageCounts[lang] else { return }
        if current <= 1 {
            languageCounts.removeValue(forKey: lang)
        } else {
            languageCounts[lang] = current - 1
        }
    }

    public var count: Int {
        rows.count
    }

    /// Inserts a clip, or replaces the row it already has, at the place its timestamp gives it.
    @discardableResult
    public mutating func apply(upserting items: [ClipboardItem]) -> Bool {
        guard items.count > Self.batchUpsertThreshold else {
            return applyIndividually(upserting: items)
        }
        return applyBatch(upserting: items)
    }

    private static let batchUpsertThreshold = 8

    private mutating func applyIndividually(upserting items: [ClipboardItem]) -> Bool {
        var filterScopeChanged = false
        for item in items {
            let row = HistoryRow(item, includingText: hasSearchText)
            if let existing = rows.firstIndex(where: { $0.modelID == row.modelID }) {
                removeLanguage(rows[existing].languageLowercased)
                addLanguage(row.languageLowercased)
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
                addLanguage(row.languageLowercased)
                filterScopeChanged = true
            }
            rows.insert(row, at: insertionIndex(for: row.timestamp))
        }
        return filterScopeChanged
    }

    private mutating func applyBatch(upserting items: [ClipboardItem]) -> Bool {
        var filterScopeChanged = false
        let indexByModelID = Dictionary(
            rows.enumerated().map { ($1.modelID, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        var movedIndices: Set<Int> = []
        var incomingByID: [PersistentIdentifier: HistoryRow] = [:]
        for item in items {
            let row = HistoryRow(item, includingText: hasSearchText)
            if let existing = indexByModelID[row.modelID] {
                if movedIndices.contains(existing) {
                    incomingByID[row.modelID] = row
                } else if rows[existing].timestamp == row.timestamp {
                    if !rows[existing].hasSameFilterScope(as: row) { filterScopeChanged = true }
                    rows[existing] = row
                } else {
                    filterScopeChanged = true
                    movedIndices.insert(existing)
                    incomingByID[row.modelID] = row
                }
            } else {
                filterScopeChanged = true
                incomingByID[row.modelID] = row
            }
        }
        guard !incomingByID.isEmpty else {
            rebuildLanguageCounts()
            return filterScopeChanged
        }
        let incoming = incomingByID.values.sorted { $0.timestamp > $1.timestamp }
        mergeSorted(incoming: incoming, skippingIndices: movedIndices)
        rebuildLanguageCounts()
        return filterScopeChanged
    }

    private mutating func mergeSorted(incoming: [HistoryRow], skippingIndices: Set<Int>) {
        var merged: [HistoryRow] = []
        merged.reserveCapacity(rows.count - skippingIndices.count + incoming.count)
        var oldIndex = 0
        var newIndex = 0
        while oldIndex < rows.count || newIndex < incoming.count {
            if oldIndex < rows.count, skippingIndices.contains(oldIndex) {
                oldIndex += 1
                continue
            }
            if newIndex >= incoming.count {
                merged.append(rows[oldIndex])
                oldIndex += 1
            } else if oldIndex >= rows.count || incoming[newIndex].timestamp >= rows[oldIndex].timestamp {
                merged.append(incoming[newIndex])
                newIndex += 1
            } else {
                merged.append(rows[oldIndex])
                oldIndex += 1
            }
        }
        rows = merged
    }

    public mutating func apply(removing identifiers: Set<PersistentIdentifier>) {
        guard !identifiers.isEmpty else { return }
        for row in rows where identifiers.contains(row.modelID) {
            removeLanguage(row.languageLowercased)
        }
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
        let text = TextQuery(criteria.query, now: criteria.now ?? Date(), knownLanguages: languageCounts)
        if !hasSearchText, !text.isEmpty { return [] }
        if text.cannotMatch { return [] }
        let apps = criteria.searchActive ? criteria.appBundleIDs.union(criteria.sources) : criteria.appBundleIDs
        let searchActive = criteria.searchActive
        if criteria.collectionID != nil, smartCollection == nil {
            let matched = rows.filter { row in
                Self.inScope(row, criteria, apps: apps, smartCollection) && text.matches(row)
                    && (!searchActive || Self.passesChips(row, criteria))
            }
            return CollectionOrder.sortedRows(matched).map(\.id)
        }
        var result: [UUID] = []
        result.reserveCapacity(min(rows.count, 256))
        for row in rows where Self.inScope(row, criteria, apps: apps, smartCollection)
            && text.matches(row) && (!searchActive || Self.passesChips(row, criteria))
        {
            result.append(row.id)
        }
        return result
    }

    /// Whether Pinned has anything to show, without building its list.
    public func hasPinned(hidesSensitive: Bool, collectionLock: CollectionLock) -> Bool {
        rows.contains { row in
            row.isPinned && !row.isTemplate && !(hidesSensitive && row.isNSFW)
                && collectionLock.admits(collectionID: row.collectionID, in: nil)
        }
    }

    /// Hidden clips, the app chips and the collection.
    private static func inScope(
        _ row: HistoryRow, _ criteria: HistoryCriteria, apps: Set<String>, _ smartCollection: ((UUID) -> Bool)?
    )
    -> Bool {
        if let now = criteria.now, !row.isPinned, let expiry = row.expiresAt, expiry != .distantPast, expiry <= now {
            return false
        }
        if criteria.hidesSensitive, row.isNSFW { return false }
        if criteria.pinnedOnly, !row.isPinned || row.isTemplate { return false }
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

    /// Parsed query: optional `@` filter tokens / `from:` app filters combined with folded plain-text terms.
    /// Precomputes all filter sets and date windows once per search so per-row checks stay allocation-free.
    private struct TextQuery {
        let isEmpty: Bool
        let hasTokenFilters: Bool
        let parsed: ParsedSearchQuery
        let typeRawValues: Set<String>
        let dateCutoff: Date?
        let dateBefore: Date?
        let tagChecks: [(prefix: String, wholeLanguage: Bool)]
        let needle: [UInt8]
        let cannotMatch: Bool

        init(_ raw: String, now: Date, knownLanguages: [String: Int]) {
            let parsed = SearchTokenParser.parse(raw)
            self.parsed = parsed
            isEmpty = parsed.isEmpty
            hasTokenFilters = parsed.hasStructuredFilters
            typeRawValues = parsed.types.isEmpty ? [] : Set(parsed.types.map(\.rawValue))
            if parsed.dateFilter != .all {
                let window = ShelfFilter(
                    hidesSensitive: false, searchActive: true, types: [], sources: [],
                    date: parsed.dateFilter, sensitiveOnly: false, now: now
                )
                dateCutoff = window.dateCutoff
                dateBefore = window.dateBefore
            } else {
                dateCutoff = nil
                dateBefore = nil
            }
            // A whole language name ("java") means that language alone; only a part of a name ("javas") is a prefix.
            tagChecks = parsed.tagPrefixes.map { prefix in
                let exact = !prefix.isEmpty && (knownLanguages[prefix] ?? 0) > 0
                return (prefix, exact)
            }
            needle = parsed.text.isEmpty ? [] : Array(SearchMatching.fold(parsed.text).utf8)
            cannotMatch = needle.contains(HistoryRow.separator)
        }

        func matches(_ row: HistoryRow) -> Bool {
            if isEmpty { return true }
            if hasTokenFilters, !matchesTokens(row) { return false }
            return needle.isEmpty || row.contains(needle)
        }

        private func matchesTokens(_ row: HistoryRow) -> Bool {
            matchesFlagsAndKind(row) && matchesDateAndTags(row)
        }

        private func matchesFlagsAndKind(_ row: HistoryRow) -> Bool {
            if parsed.sensitiveOnly, !row.isSecret, !row.isNSFW { return false }
            if parsed.nsfwOnly, !row.isNSFW { return false }
            if parsed.pinnedOnly, !row.isPinned { return false }
            if parsed.snippetsOnly, !row.isTemplate,
               !row.tagsLowercased.contains(where: { $0.hasPrefix("snippet") })
            { return false }
            if parsed.remoteOnly, !row.isRemote { return false }
            if !typeRawValues.isEmpty, !typeRawValues.contains(row.typeRaw) { return false }
            return true
        }

        private func matchesDateAndTags(_ row: HistoryRow) -> Bool {
            if parsed.anyMark, row.mark == nil { return false }
            if !parsed.marks.isEmpty, !(row.mark.map(parsed.marks.contains) ?? false) { return false }
            if let cutoff = dateCutoff, row.timestamp < cutoff { return false }
            if let before = dateBefore, row.timestamp >= before { return false }
            if !parsed.appFilters.isEmpty {
                guard let bundle = row.sourceBundleIDLowercased else { return false }
                for app in parsed.appFilters where !bundle.contains(app) {
                    return false
                }
            }
            for check in tagChecks where !matchesTagOrLanguage(row, check) {
                return false
            }
            return true
        }

        private func matchesTagOrLanguage(_ row: HistoryRow, _ check: (prefix: String, wholeLanguage: Bool)) -> Bool {
            if row.tagsLowercased.contains(where: { $0.hasPrefix(check.prefix) }) { return true }
            guard let language = row.languageLowercased, !check.prefix.isEmpty else { return false }
            return check.wholeLanguage ? language == check.prefix : language.hasPrefix(check.prefix)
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
