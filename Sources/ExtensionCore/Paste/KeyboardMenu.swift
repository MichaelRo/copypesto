// SPDX-License-Identifier: MIT
import Foundation

/// What Pesto's keyboard shows (ADR 0022): chips like the Mac shelf's (Recent, Pinned, Snippets when they have
/// clips, then the collections the person chose) and a search by the word before the caret. Without Full Access iOS
/// keeps the shared container and the shared Keychain group closed to a keyboard, so the set is not even asked for.
public struct KeyboardMenu: Equatable, Sendable {
    public enum State: Equatable, Sendable {
        case restricted
        /// No set, or one that would not open: Insert from Pesto is off, or Pesto has not written it yet.
        case unavailable
        case locked
        case empty
        case ready
    }

    public typealias Chip = QuickInsertMenu.Chip
    public typealias ChipLabel = QuickInsertMenu.ChipLabel

    public let state: State
    public let chips: [ChipLabel]
    public let returnsAfterInsert: Bool
    public let accent: WidgetSnapshot.Theme
    public let keyboardSize: KeyboardSize
    public let setCreatedAt: Date?
    /// When the set's unlock grace window runs out; nil when no timed lock is active.
    public let expiresAt: Date?
    /// The person's Apple Intelligence switch, carried by the set (ADR 0022): Ask may use the model only while it is
    /// on.
    public let asksWithModel: Bool
    /// Mirrors `Setting.screenSharingPrivacy`: blur/hide keyboard clips during screen recording or sharing only when
    /// enabled.
    public let hidesWhileCaptured: Bool
    /// The icons of the listed clips' apps (ADR 0022); none while locked.
    public let appIcons: [String: Data]
    private let entries: [QuickInsertEntry]
    private let collections: [QuickInsertCollection]
    private let allEntries: [QuickInsertEntry]
    private let pinnedEntries: [QuickInsertEntry]
    private let snippetEntries: [QuickInsertEntry]
    private let entriesByCollection: [UUID: [QuickInsertEntry]]
    private let searchIndex: KeyboardSearchIndex

    public var availableKinds: Set<ClipboardType> {
        Set(allEntries.map(\.kind))
    }

    public var hasPinnedEntries: Bool {
        !pinnedEntries.isEmpty
    }

    public var hasSnippetEntries: Bool {
        !snippetEntries.isEmpty
    }

    public var hasRemoteEntries: Bool {
        allEntries.contains(where: \.fromAnotherDevice)
    }

    public var availableSources: [QuickInsertMenu.SourceOption] {
        var seen = Set<String>()
        var result: [QuickInsertMenu.SourceOption] = []
        for entry in allEntries {
            guard let bundleID = entry.sourceBundleID, !bundleID.isEmpty,
                  seen.insert(bundleID).inserted else { continue }
            let label = entry.source?.trimmingCharacters(in: .whitespacesAndNewlines)
            let name = (label?.isEmpty == false ? label : nil) ?? bundleID
            result.append(QuickInsertMenu.SourceOption(bundleID: bundleID, name: name))
        }
        return result
    }

    public func isLockedAt(_ now: Date) -> Bool {
        if state == .locked { return true }
        guard let expiresAt else { return false }
        if let setCreatedAt, now < setCreatedAt { return true }
        return now >= expiresAt
    }

    public init(hasFullAccess: Bool, loadSet: () -> QuickInsertSet?) {
        self.init(hasFullAccess: hasFullAccess, now: .now, loadSet: loadSet)
    }

    public init(hasFullAccess: Bool, now: Date, loadSet: () -> QuickInsertSet?) {
        guard hasFullAccess else {
            state = .restricted
            chips = []
            returnsAfterInsert = true
            accent = .brand
            keyboardSize = .system
            setCreatedAt = nil
            expiresAt = nil
            asksWithModel = false
            hidesWhileCaptured = false
            appIcons = [:]
            entries = []
            collections = []
            allEntries = []
            pinnedEntries = []
            snippetEntries = []
            entriesByCollection = [:]
            searchIndex = KeyboardSearchIndex(entries: [])
            return
        }
        let set = loadSet()
        let activeSet = (set?.keyboardEnabled == true) ? set : nil
        let isLocked = activeSet?.isLockedAt(now) == true
        let filteredEntries: [QuickInsertEntry] = isLocked ? [] : (activeSet?.entries ?? []).filter {
            !$0.expandsOnInsert || TemplateExpander.fillsWithoutSystemContext($0.text)
        }
        let activeCollections = isLocked ? [] : (activeSet?.collections ?? [])
        entries = filteredEntries
        collections = activeCollections
        let buckets = Self.buildBuckets(entries: filteredEntries, collections: activeCollections)
        allEntries = buckets.all
        pinnedEntries = buckets.pinned
        snippetEntries = buckets.snippets
        entriesByCollection = buckets.byCollection
        searchIndex = KeyboardSearchIndex(entries: filteredEntries)
        appIcons = isLocked ? [:] : (activeSet?.appIcons ?? [:])
        returnsAfterInsert = activeSet?.returnsAfterInsert ?? true
        accent = activeSet?.accent ?? .brand
        keyboardSize = activeSet?.keyboardSize ?? .system
        setCreatedAt = activeSet?.createdAt
        expiresAt = isLocked ? nil : activeSet?.expiresAt
        asksWithModel = activeSet?.asksWithModel ?? false
        hidesWhileCaptured = isLocked ? false : (activeSet?.hidesWhileCaptured ?? false)
        if activeSet == nil {
            state = .unavailable
        } else if isLocked {
            state = .locked
        } else if entries.isEmpty {
            state = .empty
        } else {
            state = .ready
        }
        chips = Self.makeChips(buckets: buckets, collections: activeCollections)
    }

    private static func makeChips(
        buckets: Buckets,
        collections: [QuickInsertCollection]
    )
    -> [ChipLabel] {
        var result: [ChipLabel] = []
        if !buckets.all.isEmpty {
            result.append(ChipLabel(chip: .all, title: String(localized: "All"), symbolName: "tray.full"))
        }
        if !buckets.pinned.isEmpty {
            result.append(ChipLabel(chip: .pinned, title: String(localized: "Pinned"), symbolName: "pin"))
        }
        if !buckets.snippets.isEmpty {
            result.append(
                ChipLabel(chip: .snippets, title: String(localized: "Snippets"), symbolName: "text.badge.plus")
            )
        }
        var seenCollections = Set<UUID>()
        for collection in collections where seenCollections.insert(collection.id).inserted {
            guard let items = buckets.byCollection[collection.id], !items.isEmpty else { continue }
            result.append(ChipLabel(
                chip: .collection(collection.id),
                title: collection.name,
                symbolName: collection.symbolName,
                color: collection.color
            ))
        }
        return result
    }

    public func entries(for chip: Chip) -> [QuickInsertEntry] {
        switch chip {
        case .all:
            allEntries
        case .pinned:
            pinnedEntries
        case .snippets:
            snippetEntries
        case let .collection(id):
            entriesByCollection[id] ?? []
        }
    }

    public func warmSearchIndex() {
        searchIndex.warm()
    }

    public func clearSearchIndex() {
        searchIndex.clear()
    }

    private struct Buckets {
        let all: [QuickInsertEntry]
        let pinned: [QuickInsertEntry]
        let snippets: [QuickInsertEntry]
        let byCollection: [UUID: [QuickInsertEntry]]
    }

    private static func buildBuckets(
        entries: [QuickInsertEntry],
        collections: [QuickInsertCollection]
    )
    -> Buckets {
        guard !entries.isEmpty else {
            return Buckets(all: [], pinned: [], snippets: [], byCollection: [:])
        }
        var byID: [UUID: QuickInsertEntry] = [:]
        byID.reserveCapacity(entries.count)
        var uniqueEntries: [QuickInsertEntry] = []
        uniqueEntries.reserveCapacity(entries.count)
        var pinned: [QuickInsertEntry] = []
        var snippets: [QuickInsertEntry] = []
        for entry in entries {
            guard byID[entry.id] == nil else { continue }
            byID[entry.id] = entry
            uniqueEntries.append(entry)
            if entry.section == .pinned { pinned.append(entry) }
            if entry.expandsOnInsert { snippets.append(entry) }
        }
        var byCollection: [UUID: [QuickInsertEntry]] = [:]
        byCollection.reserveCapacity(collections.count)
        for collection in collections where byCollection[collection.id] == nil {
            var seen = Set<UUID>()
            seen.reserveCapacity(collection.entryIDs.count)
            byCollection[collection.id] = collection.entryIDs.compactMap { entryID in
                guard seen.insert(entryID).inserted else { return nil }
                return byID[entryID]
            }
        }
        // Newest first, preserving original order on equal timestamps (matching the shelf's All).
        let all = uniqueEntries
            .enumerated()
            .sorted {
                $0.element.date != $1.element.date ? $0.element.date > $1.element.date : $0.offset < $1.offset
            }
            .map(\.element)
        return Buckets(all: all, pinned: pinned, snippets: snippets, byCollection: byCollection)
    }

    /// Every clip the set carries, once, that matches `word`: those whose title starts with it first, then those
    /// whose title or text holds it, each in the set's order; case, accents, Hebrew niqqud and final forms are ignored.
    /// Also understands keyboard-only `@` filter tokens (`@pinned`, `@snippets`, `@link`, `@image`, `@code`, `@today`,
    /// `from:safari`, etc.) combined with free-text words.
    public func entries(matching word: String, now: Date = .now, calendar: Calendar = .current) -> [QuickInsertEntry] {
        let parsed = SearchTokenParser.parse(word)
        guard !parsed.isEmpty else { return [] }
        let matchedByText: [QuickInsertEntry]
        if parsed.text.isEmpty {
            matchedByText = entries(for: .all)
        } else {
            let needleBytes = KeyboardSearchIndex.foldedUTF8(parsed.text)
            guard !needleBytes.isEmpty else { return [] }
            let rows = searchIndex.rows
            let leading = rows.filter { $0.labelBytes.starts(with: needleBytes) }
            let leadingIDs = Set(leading.map(\.entry.id))
            let inside = rows.filter { row in
                guard !leadingIDs.contains(row.entry.id) else { return false }
                return KeyboardSearchIndex.contains(row.labelBytes, needle: needleBytes)
                    || row.extraBodyBytes.contains { KeyboardSearchIndex.contains($0, needle: needleBytes) }
            }
            matchedByText = (leading + inside).map(\.entry)
        }
        guard parsed.hasStructuredFilters else { return matchedByText }
        return filterEntries(matchedByText, by: parsed, now: now, calendar: calendar)
    }

    private func filterEntries(
        _ items: [QuickInsertEntry],
        by parsed: ParsedSearchQuery,
        now: Date,
        calendar: Calendar
    )
    -> [QuickInsertEntry] {
        let interval = parsed.dateFilter.interval(now: now, calendar: calendar)
        let endsBefore: Date? = switch parsed.dateFilter {
        case .yesterday, .custom: interval?.end
        case .all, .today, .week, .month, .last: nil
        }
        // QuickInsert never contains secrets, NSFW, marks, or tags: fail closed instead of dumping every clip.
        if parsed.sensitiveOnly || parsed.nsfwOnly || parsed.anyMark
            || !parsed.marks.isEmpty || !parsed.tagPrefixes.isEmpty
        {
            return []
        }
        return items.filter { entry in
            if parsed.pinnedOnly, entry.section != .pinned { return false }
            if parsed.snippetsOnly, !entry.expandsOnInsert { return false }
            if parsed.remoteOnly, !entry.fromAnotherDevice { return false }
            if !parsed.types.isEmpty, !parsed.types.contains(entry.kind) { return false }
            if let start = interval?.start, entry.date < start { return false }
            if let end = endsBefore, entry.date >= end { return false }
            if !parsed.appFilters.isEmpty {
                let bundle = entry.sourceBundleID?.lowercased() ?? ""
                let sourceName = entry.source?.lowercased() ?? ""
                let compactName = sourceName.replacingOccurrences(of: " ", with: "")
                guard parsed.appFilters.allSatisfy({
                    bundle.contains($0) || sourceName.contains($0) || compactName.contains($0)
                }) else {
                    return false
                }
            }
            return true
        }
    }

    /// What a question asked for (ADR 0022): the keywords as `entries(matching:)` finds them, else every clip newest
    /// first, narrowed to any of `types` and to `range` with the shelf's edges: from its start, and before its end
    /// only for a finished day or a chosen range, so a clip dated a little ahead of the clock is still today's.
    public func entries(
        keywords: String,
        types: [ClipboardType],
        range: SearchDateFilter,
        remoteOnly: Bool = false,
        sensitiveOnly: Bool = false,
        now: Date,
        calendar: Calendar = .current
    )
    -> [QuickInsertEntry] {
        guard !sensitiveOnly else { return [] }
        let words = keywords.trimmingCharacters(in: .whitespacesAndNewlines)
        let found = words.isEmpty ? entries(for: .all) : entries(matching: words)
        let kinds = Set(types)
        let interval = range.interval(now: now, calendar: calendar)
        let endsBefore: Date? = switch range {
        case .yesterday, .custom: interval?.end
        case .all, .today, .week, .month, .last: nil
        }
        return found.filter { entry in
            (!remoteOnly || entry.fromAnotherDevice)
                && (kinds.isEmpty || kinds.contains(entry.kind))
                && interval.map { entry.date >= $0.start } ?? true
                && endsBefore.map { entry.date < $0 } ?? true
        }
    }
}

public extension KeyboardMenu {
    func appIcon(for entry: QuickInsertEntry) -> Data? {
        entry.sourceBundleID.flatMap { appIcons[$0] }
    }
}
