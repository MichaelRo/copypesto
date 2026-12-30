// SPDX-License-Identifier: MIT
import Foundation

/// The AutoFill picker's list: the set's clips in their sections, narrowed by a search.
public struct QuickInsertMenu: Equatable, Sendable {
    public enum State: Equatable, Sendable {
        /// No set, or one that would not open: the feature is off, or Pesto has not written it yet.
        case unavailable
        case locked
        case empty
        case ready
    }

    public struct Group: Equatable, Identifiable, Sendable {
        public let section: QuickInsertEntry.Section
        /// Set for a collection the person chose (ADR 0022), whose name titles the group.
        public let collection: QuickInsertCollection?
        public let entries: [QuickInsertEntry]

        public var id: String {
            collection.map { "collection:\($0.id.uuidString)" } ?? "section:\(section.rawValue)"
        }

        init(section: QuickInsertEntry.Section, collection: QuickInsertCollection? = nil, entries: [QuickInsertEntry]) {
            self.section = section
            self.collection = collection
            self.entries = entries
        }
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
    public let accent: WidgetSnapshot.Theme?
    public let chips: [ChipLabel]
    /// Whether the on-device model is enabled for Ask Pesto inside AutoFill (ADR 0022).
    public let asksWithModel: Bool
    /// When the set was written, so clock rollback locks it the same way `QuickInsertSet.isLockedAt` does.
    public let setCreatedAt: Date?
    /// When the set's unlock grace window runs out; nil when no timed lock is active.
    public let expiresAt: Date?
    /// The icons of the listed clips' apps (ADR 0022); none while locked.
    public let appIcons: [String: Data]
    private let entries: [QuickInsertEntry]
    private let collections: [QuickInsertCollection]

    /// Structured filter options applied in AutoFill search alongside `@` tokens and free-text queries.
    public struct Filter: Equatable, Sendable {
        public var kinds: Set<ClipboardType>
        public var dateFilter: SearchDateFilter
        public var sourceBundleID: String?
        public var otherDevicesOnly: Bool

        public init(
            kinds: Set<ClipboardType> = [],
            dateFilter: SearchDateFilter = .all,
            sourceBundleID: String? = nil,
            otherDevicesOnly: Bool = false
        ) {
            self.kinds = kinds
            self.dateFilter = dateFilter
            self.sourceBundleID = sourceBundleID
            self.otherDevicesOnly = otherDevicesOnly
        }

        public var isActive: Bool {
            !kinds.isEmpty || dateFilter != .all || sourceBundleID != nil || otherDevicesOnly
        }
    }

    public struct SourceOption: Equatable, Identifiable, Sendable {
        public let bundleID: String
        public let name: String

        public var id: String {
            bundleID
        }
    }

    /// Text-insertable kinds actually present in the loaded set, in stable display order (never `.image` or `.file`).
    public var availableKinds: [ClipboardType] {
        let present = Set(entries.map(\.kind))
        return [.text, .url, .code, .color].filter { present.contains($0) }
    }

    /// Distinct source apps present in the loaded set, ordered by most recent clip first.
    public var availableSources: [SourceOption] {
        var seen = Set<String>()
        var result: [SourceOption] = []
        for entry in entries {
            guard let bundleID = entry.sourceBundleID, !bundleID.isEmpty,
                  seen.insert(bundleID).inserted else { continue }
            let label = entry.source?.trimmingCharacters(in: .whitespacesAndNewlines)
            let name = (label?.isEmpty == false ? label : nil) ?? bundleID
            result.append(SourceOption(bundleID: bundleID, name: name))
        }
        return result
    }

    public var hasRemoteEntries: Bool {
        entries.contains(where: \.fromAnotherDevice)
    }

    public func isLockedAt(_ now: Date) -> Bool {
        if state == .locked { return true }
        guard let expiresAt else { return false }
        if let setCreatedAt, now < setCreatedAt { return true }
        return now >= expiresAt
    }

    public init(set: QuickInsertSet?) {
        self.init(set: set, now: .now)
    }

    public init(set: QuickInsertSet?, now: Date) {
        let activeSet = (set?.autoFillEnabled == true) ? set : nil
        let isLocked = activeSet?.isLockedAt(now) == true
        accent = set?.accent
        asksWithModel = isLocked ? false : (activeSet?.asksWithModel ?? false)
        setCreatedAt = isLocked ? nil : activeSet?.createdAt
        expiresAt = isLocked ? nil : activeSet?.expiresAt
        let loadedEntries = isLocked ? [] : (activeSet?.entries ?? []).filter { $0.kind != .image }
        let loadedCollections = isLocked ? [] : (activeSet?.collections ?? [])
        entries = loadedEntries
        collections = loadedCollections
        appIcons = isLocked ? [:] : (activeSet?.appIcons ?? [:])
        if activeSet == nil {
            state = .unavailable
        } else if isLocked {
            state = .locked
        } else if loadedEntries.isEmpty {
            state = .empty
        } else {
            state = .ready
        }
        let sectionChips: [ChipLabel] = [
            ChipLabel(chip: .pinned, title: String(localized: "Pinned"), symbolName: "pin"),
            ChipLabel(chip: .snippets, title: String(localized: "Snippets"), symbolName: "text.badge.plus")
        ]
        let carried = Set(loadedEntries.map(\.id))
        let availableSections = sectionChips.filter { label in
            loadedEntries.contains { Self.section(of: label.chip) == $0.section }
        }
        let availableCollections = loadedCollections
            .filter { $0.entryIDs.contains(where: carried.contains) }
            .map { ChipLabel(chip: .collection($0.id), title: $0.name, symbolName: $0.symbolName, color: $0.color) }
        chips = (loadedEntries.isEmpty ? [] : [ChipLabel(
            chip: .all,
            title: String(localized: "All"),
            symbolName: "square.grid.2x2"
        )])
            + availableSections + availableCollections
    }

    private struct EntryMatcher {
        let parsed: ParsedSearchQuery
        let filter: Filter
        let needle: String
        let parsedRange: (start: Date?, end: Date?)
        let filterRange: (start: Date?, end: Date?)

        func matches(_ entry: QuickInsertEntry) -> Bool {
            guard matchesFlags(entry), matchesDates(entry), matchesSource(entry) else { return false }
            if needle.isEmpty { return true }
            let fields = [entry.customTitle, entry.ogTitle, entry.title, entry.text, entry.source]
            return fields.contains { raw in
                guard let raw, !raw.isEmpty else { return false }
                return QuickInsertMenu.foldForSearch(raw).contains(needle)
            }
        }

        private func matchesFlags(_ entry: QuickInsertEntry) -> Bool {
            if parsed.pinnedOnly, entry.section != .pinned { return false }
            if parsed.snippetsOnly, !entry.expandsOnInsert { return false }
            if parsed.remoteOnly || filter.otherDevicesOnly, !entry.fromAnotherDevice { return false }
            if !parsed.types.isEmpty, !parsed.types.contains(entry.kind) { return false }
            if !filter.kinds.isEmpty, !filter.kinds.contains(entry.kind) { return false }
            return true
        }

        private func matchesDates(_ entry: QuickInsertEntry) -> Bool {
            if let start = parsedRange.start, entry.date < start { return false }
            if let end = parsedRange.end, entry.date >= end { return false }
            if let start = filterRange.start, entry.date < start { return false }
            if let end = filterRange.end, entry.date >= end { return false }
            return true
        }

        private func matchesSource(_ entry: QuickInsertEntry) -> Bool {
            if let bundleID = filter.sourceBundleID, entry.sourceBundleID != bundleID { return false }
            guard !parsed.appFilters.isEmpty else { return true }
            let bundle = entry.sourceBundleID?.lowercased() ?? ""
            let sourceName = entry.source?.lowercased() ?? ""
            let compactName = sourceName.replacingOccurrences(of: " ", with: "")
            return parsed.appFilters.allSatisfy {
                bundle.contains($0) || sourceName.contains($0) || compactName.contains($0)
            }
        }
    }

    private static func dateBounds(
        for dateFilter: SearchDateFilter, now: Date, calendar: Calendar
    )
    -> (start: Date?, end: Date?) {
        let interval = dateFilter.interval(now: now, calendar: calendar)
        let endsBefore: Date? = switch dateFilter {
        case .yesterday, .custom: interval?.end
        case .all, .today, .week, .month, .last: nil
        }
        return (interval?.start, endsBefore)
    }

    /// All clips newest-first in a single flat group (matching Keyboard All and Library); or a single chip's group.
    /// Supports `@` filter tokens (`@pinned`, `@snippets`, `@link`, `@code`, `@color`, `@today`, `from:<app>`, etc.),
    /// structured `Filter` selections, Hebrew niqqud/diacritic folding, and title/customTitle/ogTitle/text search.
    public func groups(
        matching query: String,
        chip: Chip = .all,
        filter: Filter = Filter(),
        now: Date = .now,
        calendar: Calendar = .current
    )
    -> [Group] {
        let parsed = SearchTokenParser.parse(query)
        // QuickInsert never contains secrets, NSFW, marks, or tags: fail closed instead of dumping every clip.
        if parsed.sensitiveOnly || parsed.nsfwOnly || parsed.anyMark
            || !parsed.marks.isEmpty || !parsed.tagPrefixes.isEmpty
        {
            return []
        }
        let matcher = EntryMatcher(
            parsed: parsed,
            filter: filter,
            needle: Self.foldForSearch(parsed.text),
            parsedRange: Self.dateBounds(for: parsed.dateFilter, now: now, calendar: calendar),
            filterRange: Self.dateBounds(for: filter.dateFilter, now: now, calendar: calendar)
        )
        let found = entries.filter(matcher.matches)
        let byID = Dictionary(entries.map { ($0.id, $0) }) { first, _ in first }
        switch chip {
        case .all:
            var seen = Set<UUID>()
            let collectionEntries = collections.flatMap { collection in
                collection.entryIDs.compactMap { byID[$0] }.filter(matcher.matches)
            }
            let ordered = (found + collectionEntries)
                .filter { seen.insert($0.id).inserted }
                .enumerated()
                .sorted { lhs, rhs in
                    lhs.element.date != rhs.element.date
                        ? lhs.element.date > rhs.element.date
                        : lhs.offset < rhs.offset
                }
                .map(\.element)
            return ordered.isEmpty ? [] : [Group(section: .pinned, entries: ordered)]
        case .pinned, .snippets:
            guard let section = Self.section(of: chip) else { return [] }
            let inSection = found.filter { $0.section == section }
            return inSection.isEmpty ? [] : [Group(section: section, entries: inSection)]
        case let .collection(id):
            guard let collection = collections.first(where: { $0.id == id }) else { return [] }
            let members = collection.entryIDs.compactMap { byID[$0] }.filter(matcher.matches)
            return members.isEmpty ? [] : [Group(section: .collection, collection: collection, entries: members)]
        }
    }

    /// Ask Pesto filter path for AutoFill (ADR 0022): mirrors `KeyboardMenu.entries(keywords:types:range:...)`
    /// while honoring `remoteOnly` and failing closed on `sensitiveOnly`.
    public func groups(
        keywords: String,
        types: [ClipboardType],
        range: SearchDateFilter,
        remoteOnly: Bool = false,
        sensitiveOnly: Bool = false,
        chip: Chip = .all,
        now: Date = .now,
        calendar: Calendar = .current
    )
    -> [Group] {
        guard !sensitiveOnly else { return [] }
        let filter = Filter(
            kinds: Set(types),
            dateFilter: range,
            otherDevicesOnly: remoteOnly
        )
        return groups(matching: keywords, chip: chip, filter: filter, now: now, calendar: calendar)
    }

    private static func hasTitlePrefix(_ entry: QuickInsertEntry, needle: String) -> Bool {
        let primary = entry.customTitle ?? entry.ogTitle ?? entry.title
        return foldForSearch(primary).hasPrefix(needle)
    }

    private static func foldForSearch(_ raw: String) -> String {
        let folded = raw.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        guard folded.unicodeScalars.contains(where: { $0.value >= 0x0591 && $0.value <= 0x05F4 }) else {
            return folded
        }
        var out = String.UnicodeScalarView()
        out.reserveCapacity(folded.unicodeScalars.count)
        for scalar in folded.unicodeScalars {
            let code = scalar.value
            if code >= 0x0591, code <= 0x05C7 { continue } // Hebrew niqqud & cantillation
            let mapped: UInt32 = switch code {
            case 0x05DA: 0x05DB // ך -> כ
            case 0x05DD: 0x05DE // ם -> מ
            case 0x05DF: 0x05E0 // ן -> נ
            case 0x05E3: 0x05E4 // ף -> פ
            case 0x05E5: 0x05E6 // ץ -> צ
            default: code
            }
            if let next = UnicodeScalar(mapped) {
                out.append(next)
            }
        }
        return String(out)
    }

    private static func section(of chip: Chip) -> QuickInsertEntry.Section? {
        switch chip {
        case .pinned: .pinned
        case .snippets: .snippets
        case .all, .collection: nil
        }
    }
}

public extension QuickInsertMenu {
    func appIcon(for entry: QuickInsertEntry) -> Data? {
        entry.sourceBundleID.flatMap { appIcons[$0] }
    }
}
