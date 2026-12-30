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

/// One clip reduced to compact plain values, so filtering the history for a keystroke reads no SwiftData property at
/// all: a `@Model` getter costs about 0.65 µs, and the shelf used to make some twenty per clip per keystroke.
public struct HistoryRow: Sendable {
    struct Flags: OptionSet, Equatable {
        let rawValue: UInt8
        static let nsfw = Flags(rawValue: 1 << 0)
        static let secret = Flags(rawValue: 1 << 1)
        static let remote = Flags(rawValue: 1 << 2)
        static let pinned = Flags(rawValue: 1 << 3)
        static let template = Flags(rawValue: 1 << 4)
    }

    public let id: UUID
    public let modelID: PersistentIdentifier
    let timestamp: Date
    public let copiedAt: Date
    let typeBit: UInt8
    let flags: Flags
    let expiresAt: Date?
    let collectionID: UUID?
    public let collectionOrder: Int?
    let tagsLowercased: [String]
    let mark: ClipMark?

    /// Transient values populated in `init` and replaced by interned table indices when absorbed into `HistoryIndex`.
    var pendingBundleID: String?
    var pendingLanguage: String?
    var bundleIDIndex: UInt16 = 0
    var languageIndex: UInt16 = 0

    /// Transient folded haystack bytes moved into `HistoryIndex.haystackArena` on insertion so 5,000 rows share one
    /// contiguous byte buffer instead of 5,000 separate heap allocations.
    var pendingHaystack: [UInt8]
    var arenaOffset: Int32 = 0
    var arenaLength: Int32 = 0

    static let separator: UInt8 = 0x01

    var isNSFW: Bool {
        flags.contains(.nsfw)
    }

    var isSecret: Bool {
        flags.contains(.secret)
    }

    var isRemote: Bool {
        flags.contains(.remote)
    }

    var isPinned: Bool {
        flags.contains(.pinned)
    }

    var isTemplate: Bool {
        flags.contains(.template)
    }

    func hasSameFilterScope(as other: HistoryRow) -> Bool {
        typeBit == other.typeBit
            && bundleIDIndex == other.bundleIDIndex
            && pendingBundleID == other.pendingBundleID
            && flags == other.flags
            && expiresAt == other.expiresAt
            && collectionID == other.collectionID
            && collectionOrder == other.collectionOrder
            && copiedAt == other.copiedAt
            && tagsLowercased == other.tagsLowercased
            && mark == other.mark
    }

    static func typeBit(for raw: String) -> UInt8 {
        switch raw {
        case ClipboardType.text.rawValue: 1 << 0
        case ClipboardType.url.rawValue: 1 << 1
        case ClipboardType.image.rawValue: 1 << 2
        case ClipboardType.file.rawValue: 1 << 3
        case ClipboardType.color.rawValue: 1 << 4
        case ClipboardType.code.rawValue: 1 << 5
        default: 1 << 6
        }
    }

    public init(_ item: ClipboardItem, includingText: Bool = true) {
        id = item.id
        modelID = item.persistentModelID
        let ts = item.timestamp
        timestamp = ts
        let rawType = item.typeRaw
        typeBit = Self.typeBit(for: rawType)
        pendingBundleID = item.sourceBundleID
        var rowFlags: Flags = []
        if item.isNSFW { rowFlags.insert(.nsfw) }
        if item.sensitivityRaw != nil { rowFlags.insert(.secret) }
        if item.isRemote { rowFlags.insert(.remote) }
        if item.isPinned { rowFlags.insert(.pinned) }
        let isTemplate = item.isTemplate
        if isTemplate { rowFlags.insert(.template) }
        flags = rowFlags
        expiresAt = item.expiresAt
        collectionID = item.collectionID
        let metadata = item.metadata
        copiedAt = metadata.copiedAt ?? ts
        collectionOrder = metadata.collectionOrder
        mark = metadata.mark
        let tags = metadata.tags
        var loweredTags = tags.map { $0.lowercased() }
        if isTemplate, !loweredTags.contains("snippets") {
            loweredTags.append("snippets")
        }
        tagsLowercased = loweredTags
        pendingLanguage = item.detectedLanguage?.lowercased()
        guard includingText else {
            pendingHaystack = []
            return
        }
        pendingHaystack = Self.buildHaystack(
            item: item, rawType: rawType, metadata: metadata, tags: tags, flags: rowFlags
        )
    }

    /// Single-decrypt haystack builder: decrypts `gridPreview` once without populating `PreviewTextCache.foldedEntries`
    /// (5,000 dead duplicate strings), matching `ClipboardItem.searchableGridPreview` semantics bit-for-bit.
    private static func buildHaystack(
        item: ClipboardItem,
        rawType: String,
        metadata: ItemMetadata,
        tags: [String],
        flags: Flags
    )
    -> [UInt8] {
        let rawPreview = item.gridPreview
        let foldedPreview: String = if let category = item.sensitivity, item.sensitivityMaskedPreview != nil {
            SearchMatching.fold("\(rawPreview) \(category.searchName)")
        } else {
            SearchMatching.fold(rawPreview)
        }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(foldedPreview.utf8.count + 32)
        bytes.append(contentsOf: foldedPreview.utf8)

        @inline(__always)
        func appendFolded(_ text: String?) {
            bytes.append(Self.separator)
            if let text, !text.isEmpty {
                bytes.append(contentsOf: SearchMatching.fold(text).utf8)
            }
        }
        appendFolded(metadata.customTitle)
        appendFolded(metadata.userNote)
        for tag in tags {
            appendFolded(tag)
        }
        appendFolded(metadata.ogTitle)
        appendFolded(metadata.ogSiteName)
        if flags.contains(.template) {
            bytes.append(Self.separator)
            bytes.append(contentsOf: "snippets".utf8)
        }
        if !flags.contains(.secret), !flags.contains(.nsfw), metadata.alwaysCovered != true {
            for label in searchableCardLabels(typeRaw: rawType, text: rawPreview) {
                appendFolded(label)
            }
        }
        return bytes
    }

    /// Synthesized display labels rendered on a non-secret card face (symbol name like "Em Dash", tracking carrier
    /// like "UPS", or smart link provider like "YouTube" / "WhatsApp") so typing any word shown on the card finds it.
    private static func searchableCardLabels(typeRaw: String, text: String) -> [String] {
        switch typeRaw {
        case ClipboardType.text.rawValue:
            let utf8Count = text.utf8.count
            guard utf8Count > 0, utf8Count <= 128 else { return [] }
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return [] }
            if trimmed.utf8.count <= 32, let glyph = GlyphSpecimen.parse(trimmed),
               case let .symbol(_, name) = glyph, let name
            {
                return [name]
            }
            // Tracking numbers are 10–34 ASCII alphanumerics without newlines; skip prose clips cheaply.
            if (10...34).contains(trimmed.utf8.count), !trimmed.contains("\n"),
               let entity = EntityCardSpecimen.parseInstant(trimmed),
               case let .tracking(carrier, _, _) = entity
            {
                return [carrier]
            }
            return []
        case ClipboardType.url.rawValue:
            guard let display = LinkDisplay.parse(text) else { return [] }
            let shape = CardSpecimen.linkShape(host: display.host, path: display.rest)
            return shape.searchableProvider.map { [$0] } ?? []
        default:
            return []
        }
    }
}

/// The history as rows, newest first, kept up to date from what each save changed. It holds the decrypted, folded text
/// of every clip in one contiguous byte arena, so it is dropped in O(1) whenever the history locks or is cleared.
public struct HistoryIndex: Sendable {
    public private(set) var rows: [HistoryRow]
    public private(set) var hasSearchText: Bool

    var haystackArena: [UInt8] = []
    private var deadArenaBytes = 0

    /// Index 0 is reserved for `nil`; indices `1...` hold unique bundle IDs and languages across all rows.
    var bundleIDs: [String] = [""]
    var bundleIDsLowercased: [String] = [""]
    var bundleIDToIndex: [String: UInt16] = [:]

    var languages: [String] = [""]
    var languageToIndex: [String: UInt16] = [:]
    var languageCounts: [Int] = [0]

    public init(items: [ClipboardItem]) {
        rows = []
        hasSearchText = true
        rows.reserveCapacity(items.count)
        haystackArena.reserveCapacity(items.count * 64)
        for item in items {
            var row = HistoryRow(item)
            absorb(&row)
            rows.append(row)
        }
        rows.sort { $0.timestamp > $1.timestamp }
    }

    public init(rows initialRows: [HistoryRow]) {
        rows = []
        hasSearchText = true
        rows.reserveCapacity(initialRows.count)
        haystackArena.reserveCapacity(initialRows.count * 64)
        for var row in initialRows {
            absorb(&row)
            rows.append(row)
        }
        rows.sort { $0.timestamp > $1.timestamp }
    }

    mutating func absorb(_ row: inout HistoryRow) {
        if let bundle = row.pendingBundleID {
            row.bundleIDIndex = internBundleID(bundle)
            row.pendingBundleID = nil
        }
        if let lang = row.pendingLanguage {
            let idx = internLanguage(lang)
            row.languageIndex = idx
            languageCounts[Int(idx)] += 1
            row.pendingLanguage = nil
        } else {
            precondition(row.languageIndex == 0 && row.arenaLength == 0, "HistoryRow already absorbed")
        }
        if !row.pendingHaystack.isEmpty {
            let offset = haystackArena.count
            let length = row.pendingHaystack.count
            haystackArena.append(contentsOf: row.pendingHaystack)
            row.arenaOffset = Int32(offset)
            row.arenaLength = Int32(length)
            row.pendingHaystack = []
        }
    }

    private mutating func internBundleID(_ bundle: String) -> UInt16 {
        if let existing = bundleIDToIndex[bundle] { return existing }
        guard bundleIDs.count < Int(UInt16.max) else { return 0 }
        let idx = UInt16(bundleIDs.count)
        bundleIDs.append(bundle)
        bundleIDsLowercased.append(bundle.lowercased())
        bundleIDToIndex[bundle] = idx
        return idx
    }

    private mutating func internLanguage(_ lang: String) -> UInt16 {
        if let existing = languageToIndex[lang] { return existing }
        guard languages.count < Int(UInt16.max) else { return 0 }
        let idx = UInt16(languages.count)
        languages.append(lang)
        languageCounts.append(0)
        languageToIndex[lang] = idx
        return idx
    }

    private mutating func removeLanguage(index: UInt16) {
        let i = Int(index)
        guard i > 0, i < languageCounts.count, languageCounts[i] > 0 else { return }
        languageCounts[i] -= 1
    }

    private mutating func retireArenaSlice(offset: Int32, length: Int32) {
        let start = Int(offset)
        let len = Int(length)
        guard len > 0, start >= 0, start + len <= haystackArena.count else { return }
        for i in start..<(start + len) {
            haystackArena[i] = 0
        }
        deadArenaBytes += len
    }

    private mutating func maybeCompactArena() {
        guard deadArenaBytes > 4096, deadArenaBytes * 4 > haystackArena.count else { return }
        var compacted: [UInt8] = []
        compacted.reserveCapacity(max(0, haystackArena.count - deadArenaBytes))
        for i in rows.indices {
            let len = Int(rows[i].arenaLength)
            guard len > 0 else { continue }
            let oldStart = Int(rows[i].arenaOffset)
            let newStart = compacted.count
            compacted.append(contentsOf: haystackArena[oldStart..<(oldStart + len)])
            rows[i].arenaOffset = Int32(newStart)
        }
        haystackArena = compacted
        deadArenaBytes = 0
    }

    public var count: Int {
        rows.count
    }

    /// Inserts a clip, or replaces the row it already has, at the place its timestamp gives it.
    @discardableResult
    public mutating func apply(upserting items: [ClipboardItem]) -> Bool {
        let changed = items.count > Self.batchUpsertThreshold
            ? applyBatch(upserting: items)
            : applyIndividually(upserting: items)
        maybeCompactArena()
        return changed
    }

    private static let batchUpsertThreshold = 8

    private mutating func applyIndividually(upserting items: [ClipboardItem]) -> Bool {
        var filterScopeChanged = false
        for item in items {
            var row = HistoryRow(item, includingText: hasSearchText)
            absorb(&row)
            if let existing = rows.firstIndex(where: { $0.modelID == row.modelID }) {
                let old = rows[existing]
                removeLanguage(index: old.languageIndex)
                retireArenaSlice(offset: old.arenaOffset, length: old.arenaLength)
                if old.timestamp == row.timestamp {
                    if !old.hasSameFilterScope(as: row) {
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

    private mutating func applyBatch(upserting items: [ClipboardItem]) -> Bool {
        var filterScopeChanged = false
        let indexByModelID = Dictionary(
            rows.enumerated().map { ($1.modelID, $0) },
            uniquingKeysWith: { first, _ in first }
        )
        var movedIndices: Set<Int> = []
        var incomingByID: [PersistentIdentifier: HistoryRow] = [:]
        for item in items {
            var row = HistoryRow(item, includingText: hasSearchText)
            absorb(&row)
            if let existing = indexByModelID[row.modelID] {
                if movedIndices.contains(existing) {
                    if let prev = incomingByID[row.modelID] {
                        removeLanguage(index: prev.languageIndex)
                        retireArenaSlice(offset: prev.arenaOffset, length: prev.arenaLength)
                    }
                    incomingByID[row.modelID] = row
                } else {
                    let old = rows[existing]
                    removeLanguage(index: old.languageIndex)
                    retireArenaSlice(offset: old.arenaOffset, length: old.arenaLength)
                    if old.timestamp == row.timestamp {
                        if !old.hasSameFilterScope(as: row) { filterScopeChanged = true }
                        rows[existing] = row
                    } else {
                        filterScopeChanged = true
                        movedIndices.insert(existing)
                        incomingByID[row.modelID] = row
                    }
                }
            } else {
                filterScopeChanged = true
                if let prev = incomingByID[row.modelID] {
                    removeLanguage(index: prev.languageIndex)
                    retireArenaSlice(offset: prev.arenaOffset, length: prev.arenaLength)
                }
                incomingByID[row.modelID] = row
            }
        }
        guard !incomingByID.isEmpty else { return filterScopeChanged }
        let incoming = incomingByID.values.sorted { $0.timestamp > $1.timestamp }
        mergeSorted(incoming: incoming, skippingIndices: movedIndices)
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
            removeLanguage(index: row.languageIndex)
            retireArenaSlice(offset: row.arenaOffset, length: row.arenaLength)
        }
        rows.removeAll { identifiers.contains($0.modelID) }
        maybeCompactArena()
    }

    /// Forgets the plaintext (the history locked): releases the entire byte arena in O(1) so nothing matches a typed
    /// query until the text is rebuilt.
    public mutating func dropSearchText() {
        haystackArena.removeAll(keepingCapacity: false)
        deadArenaBytes = 0
        for position in rows.indices {
            rows[position].arenaOffset = 0
            rows[position].arenaLength = 0
            rows[position].pendingHaystack = []
        }
        hasSearchText = false
    }

    public func ids() -> [UUID] {
        rows.map(\.id)
    }

    /// Whether Pinned has anything to show, without building its list.
    public func hasPinned(hidesSensitive: Bool, collectionLock: CollectionLock) -> Bool {
        rows.contains { row in
            row.isPinned && !row.isTemplate && !(hidesSensitive && row.isNSFW)
                && collectionLock.admits(collectionID: row.collectionID, in: nil)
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
