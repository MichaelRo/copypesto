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
    /// When the set was written, so clock rollback locks it the same way `QuickInsertSet.isLockedAt` does.
    public let setCreatedAt: Date?
    /// When the set's unlock grace window runs out; nil when no timed lock is active.
    public let expiresAt: Date?
    /// The icons of the listed clips' apps (ADR 0022); none while locked.
    public let appIcons: [String: Data]
    private let entries: [QuickInsertEntry]
    private let collections: [QuickInsertCollection]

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

    /// All clips newest-first in a single flat group (matching Keyboard All and Library); or a single chip's group.
    public func groups(matching query: String, chip: Chip = .all) -> [Group] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        func matches(_ entry: QuickInsertEntry) -> Bool {
            needle.isEmpty || [entry.title, entry.text].contains {
                $0.range(of: needle, options: [.caseInsensitive, .diacriticInsensitive]) != nil
            }
        }
        let found = entries.filter(matches)
        let byID = Dictionary(entries.map { ($0.id, $0) }) { first, _ in first }
        switch chip {
        case .all:
            // Newest first, matching KeyboardMenu.entries(for: .all): pinned clips keep their pin badge, not head.
            var seen = Set<UUID>()
            let collectionEntries = collections.flatMap { collection in
                collection.entryIDs.compactMap { byID[$0] }.filter(matches)
            }
            let ordered = (found + collectionEntries)
                .filter { seen.insert($0.id).inserted }
                .enumerated()
                .sorted {
                    $0.element.date != $1.element.date ? $0.element.date > $1.element.date : $0.offset < $1.offset
                }
                .map(\.element)
            return ordered.isEmpty ? [] : [Group(section: .pinned, entries: ordered)]
        case .pinned, .snippets:
            guard let section = Self.section(of: chip) else { return [] }
            let inSection = found.filter { $0.section == section }
            return inSection.isEmpty ? [] : [Group(section: section, entries: inSection)]
        case let .collection(id):
            guard let collection = collections.first(where: { $0.id == id }) else { return [] }
            let members = collection.entryIDs.compactMap { byID[$0] }.filter(matches)
            return members.isEmpty ? [] : [Group(section: .collection, collection: collection, entries: members)]
        }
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
