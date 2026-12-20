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

    public enum Chip: Hashable, Identifiable, Sendable {
        case all
        case pinned
        case snippets
        case collection(UUID)

        public var id: Self {
            self
        }
    }

    public struct ChipLabel: Equatable, Sendable {
        public let chip: Chip
        public let title: String
        public let symbolName: String
        public let color: String

        public init(chip: Chip, title: String, symbolName: String, color: String = "") {
            self.chip = chip
            self.title = title
            self.symbolName = symbolName
            self.color = color
        }
    }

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
    /// The icons of the listed clips' apps (ADR 0022); none while locked.
    public let appIcons: [String: Data]
    private let entries: [QuickInsertEntry]
    private let collections: [QuickInsertCollection]
    private let searchIndex: KeyboardSearchIndex

    public func isLockedAt(_ now: Date) -> Bool {
        state == .locked || (expiresAt.map { now >= $0 } ?? false)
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
            appIcons = [:]
            entries = []
            collections = []
            searchIndex = KeyboardSearchIndex(entries: [])
            return
        }
        let set = loadSet()
        let activeSet = (set?.keyboardEnabled == true) ? set : nil
        let isExpired = activeSet?.expiresAt.map { now >= $0 } ?? false
        let isLocked = activeSet?.isLocked == true || isExpired
        entries = isLocked ? [] : (activeSet?.entries ?? []).filter {
            !$0.expandsOnInsert || TemplateExpander.fillsWithoutSystemContext($0.text)
        }
        searchIndex = KeyboardSearchIndex(entries: entries)
        collections = isLocked ? [] : (activeSet?.collections ?? [])
        appIcons = isLocked ? [:] : (activeSet?.appIcons ?? [:])
        returnsAfterInsert = activeSet?.returnsAfterInsert ?? true
        accent = activeSet?.accent ?? .brand
        keyboardSize = activeSet?.keyboardSize ?? .system
        setCreatedAt = activeSet?.createdAt
        expiresAt = isLocked ? nil : activeSet?.expiresAt
        asksWithModel = activeSet?.asksWithModel ?? false
        if activeSet == nil {
            state = .unavailable
        } else if isLocked {
            state = .locked
        } else if entries.isEmpty {
            state = .empty
        } else {
            state = .ready
        }
        let sections: [ChipLabel] = [
            ChipLabel(chip: .pinned, title: String(localized: "Pinned"), symbolName: "pin"),
            ChipLabel(chip: .snippets, title: String(localized: "Snippets"), symbolName: "text.badge.plus")
        ]
        let found = entries
        let carried = Set(found.map(\.id))
        let allChip = found.isEmpty ? [] : [
            ChipLabel(chip: .all, title: String(localized: "All"), symbolName: "tray.full")
        ]
        chips = allChip
            + sections.filter { label in found.contains { Self.belongs($0, to: label.chip) } }
            + collections.filter { $0.entryIDs.contains(where: carried.contains) }
            .map { ChipLabel(chip: .collection($0.id), title: $0.name, symbolName: $0.symbolName, color: $0.color) }
    }

    public func entries(for chip: Chip) -> [QuickInsertEntry] {
        switch chip {
        case .all:
            // Newest first, as the shelf's All: a pinned clip keeps its pin on its card, not the head of the row.
            var seen = Set<UUID>()
            let byID = Dictionary(entries.map { ($0.id, $0) }) { first, _ in first }
            let collectionEntries = collections.flatMap { $0.entryIDs.compactMap { byID[$0] } }
            return (entries + collectionEntries)
                .filter { seen.insert($0.id).inserted }
                .enumerated()
                .sorted {
                    $0.element.date != $1.element.date ? $0.element.date > $1.element.date : $0.offset < $1.offset
                }
                .map(\.element)
        case .pinned, .snippets:
            var seen = Set<UUID>()
            return entries.filter { Self.belongs($0, to: chip) && seen.insert($0.id).inserted }
        case let .collection(id):
            let byID = Dictionary(entries.map { ($0.id, $0) }) { first, _ in first }
            var seen = Set<UUID>()
            return collections.first { $0.id == id }?.entryIDs.compactMap { entryID in
                guard seen.insert(entryID).inserted else { return nil }
                return byID[entryID]
            } ?? []
        }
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
                !leadingIDs.contains(row.entry.id) && row.bodyBytes
                    .contains { KeyboardSearchIndex.contains($0, needle: needleBytes) }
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
                guard parsed.appFilters.allSatisfy({ bundle.contains($0) }) else { return false }
            }
            return true
        }
    }

    /// What a question asked for (ADR 0022): the keywords as `entries(matching:)` finds them, else every clip newest
    /// first, narrowed to any of `types` and to `range` with the shelf's edges: from its start, and before its end
    /// only for a finished day or a chosen range, so a clip dated a little ahead of the clock is still today's.
    public func entries(
        keywords: String, types: [ClipboardType], range: SearchDateFilter, now: Date, calendar: Calendar = .current
    )
    -> [QuickInsertEntry] {
        let words = keywords.trimmingCharacters(in: .whitespacesAndNewlines)
        let found = words.isEmpty ? entries(for: .all) : entries(matching: words)
        let kinds = Set(types)
        let interval = range.interval(now: now, calendar: calendar)
        let endsBefore: Date? = switch range {
        case .yesterday, .custom: interval?.end
        case .all, .today, .week, .month, .last: nil
        }
        return found.filter { entry in
            (kinds.isEmpty || kinds.contains(entry.kind))
                && interval.map { entry.date >= $0.start } ?? true
                && endsBefore.map { entry.date < $0 } ?? true
        }
    }

    private static func belongs(_ entry: QuickInsertEntry, to chip: Chip) -> Bool {
        switch chip {
        case .pinned: entry.section == .pinned
        case .snippets: entry.expandsOnInsert
        case .all, .collection: false
        }
    }
}

public extension KeyboardMenu {
    func appIcon(for entry: QuickInsertEntry) -> Data? {
        entry.sourceBundleID.flatMap { appIcons[$0] }
    }
}
