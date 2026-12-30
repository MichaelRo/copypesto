// SPDX-License-Identifier: MIT
import Foundation
import PestoCore
import SwiftUI

enum LibraryChip: Hashable {
    static let spacing: CGFloat = 8

    case all
    case pinned
    case collection(UUID)
    case newCollection
    case scopeDivider
    case filterDivider
    case kind(ClipboardType)
    case when
    case from
    case sensitive
    case otherDevices
    /// Ask Pesto: turns the typed sentence into filters (`MobileAppState+Ask.swift`).
    case ask
    /// What Ask Pesto filtered by; choosing it takes the filters off and keeps the words.
    case asked

    var isScopeChip: Bool {
        switch self {
        case .all, .pinned, .collection: true
        default: false
        }
    }

    /// `offersAsk` is true while the search field holds words and no Ask is applied; `hasAsk` while one is.
    static func row(
        collectionIDs: [UUID],
        isSearching: Bool,
        offersAsk: Bool = false,
        hasAsk: Bool = false,
        hiddenIDs: Set<UUID> = [],
        showsScopes: Bool = true,
        showsFrom: Bool = false
    )
    -> [LibraryChip] {
        rows(
            collectionIDs: collectionIDs,
            isSearching: isSearching,
            offersAsk: offersAsk,
            hasAsk: hasAsk,
            hiddenIDs: hiddenIDs,
            showsScopes: showsScopes,
            showsFrom: showsFrom,
            splitsSearchFilters: false
        )[0]
    }

    static func rows(
        collectionIDs: [UUID],
        isSearching: Bool,
        offersAsk: Bool = false,
        hasAsk: Bool = false,
        hiddenIDs: Set<UUID> = [],
        showsScopes: Bool = true,
        showsFrom: Bool = false,
        splitsSearchFilters: Bool = false
    )
    -> [[LibraryChip]] {
        let visibleCollections = collectionIDs.filter { !hiddenIDs.contains($0) }
        let scopes: [LibraryChip] = showsScopes
            ? [.all, .pinned] + visibleCollections.map(LibraryChip.collection)
            : []
        guard isSearching else { return [scopes + [.newCollection]] }
        let asking: [LibraryChip] = (offersAsk ? [.ask] : []) + (hasAsk ? [.asked] : [])
        var filters: [LibraryChip] = [.when]
        if showsFrom { filters.append(.from) }
        filters.append(contentsOf: [.sensitive, .otherDevices])
        let kindAndFilters = LibraryScope.filteredKinds.map(LibraryChip.kind) + [.filterDivider] + filters
        if splitsSearchFilters, !scopes.isEmpty {
            return [scopes, asking + kindAndFilters]
        }
        let leading = scopes.isEmpty ? asking : asking + scopes + [.scopeDivider]
        return [leading + kindAndFilters]
    }

    var scope: LibraryScope? {
        switch self {
        case .all: .all
        case .pinned: .pinned
        case let .collection(id): .collection(id)
        case .newCollection, .scopeDivider, .filterDivider, .kind, .when, .from, .sensitive, .otherDevices, .ask,
             .asked:
            nil
        }
    }
}

struct LibraryFilter: Equatable {
    var scope: LibraryScope = .all
    var kind: ClipboardType?
    var dateFilter: SearchDateFilter = .all
    var sourceBundleID: String?
    var sensitiveOnly = false
    var otherDevicesOnly = false
    /// What Ask Pesto found in a sentence (`apply`): kinds, date range, sensitive, and remote flags beside the words.
    /// An explicit chip chosen afterwards takes over from its half.
    var askedKinds: Set<ClipboardType> = []
    var askedRange: SearchDateFilter = .all
    var askedSensitiveOnly = false
    var askedRemoteOnly = false

    var hasAsk: Bool {
        !askedKinds.isEmpty || askedRange != .all || askedSensitiveOnly || askedRemoteOnly
    }

    /// The kinds a search is narrowed to: the chosen chip, else the ones Ask found.
    var kinds: Set<ClipboardType> {
        kind.map { [$0] } ?? askedKinds
    }

    /// The date filter in force: the explicit When menu choice, else Ask Pesto's range.
    var effectiveDateFilter: SearchDateFilter {
        dateFilter != .all ? dateFilter : askedRange
    }

    var hasAnySearchFilter: Bool {
        kind != nil || dateFilter != .all || sourceBundleID != nil || sensitiveOnly || otherDevicesOnly || hasAsk
    }

    /// What the Ask chip says: its kinds, range, sensitive and remote flags, never the words (they are in the field).
    var askedSummary: String {
        AskPestoQuery(
            keywords: "",
            types: LibraryScope.filteredKinds.filter(askedKinds.contains),
            range: askedRange,
            sensitiveOnly: askedSensitiveOnly,
            remoteOnly: askedRemoteOnly
        ).summary
    }

    func isSelected(_ chip: LibraryChip) -> Bool {
        switch chip {
        case .asked: hasAsk
        case .ask: false
        case let .kind(type): kind == type
        case .when: dateFilter != .all
        case .from: sourceBundleID != nil
        case .sensitive: sensitiveOnly
        case .otherDevices: otherDevicesOnly
        default: chip.scope == scope
        }
    }

    mutating func choose(_ chip: LibraryChip) {
        switch chip {
        case let .kind(type):
            kind = kind == type ? nil : type
            askedKinds = []
        case .sensitive:
            sensitiveOnly.toggle()
            if !sensitiveOnly { askedSensitiveOnly = false }
        case .otherDevices:
            otherDevicesOnly.toggle()
            if !otherDevicesOnly { askedRemoteOnly = false }
        case .asked:
            clearAsk()
        case .when:
            chooseDate(.all)
        case .from:
            chooseSource(nil)
        case .ask:
            break
        default:
            if let chosen = chip.scope { scope = scope == chosen ? .all : chosen }
        }
    }

    mutating func chooseDate(_ chosen: SearchDateFilter) {
        dateFilter = chosen
        askedRange = .all
    }

    mutating func chooseSource(_ bundleID: String?) {
        guard let bundleID else {
            sourceBundleID = nil
            return
        }
        sourceBundleID = sourceBundleID == bundleID ? nil : bundleID
    }

    mutating func clearSearchFilters() {
        kind = nil
        dateFilter = .all
        sourceBundleID = nil
        sensitiveOnly = false
        otherDevicesOnly = false
        clearAsk()
    }

    mutating func endSearch() {
        clearSearchFilters()
    }

    /// Ask Pesto's answer replaces the kind, date, sensitive, and remote chips with what it found.
    mutating func apply(_ query: AskPestoQuery) {
        kind = nil
        dateFilter = .all
        askedKinds = Set(query.types)
        askedRange = query.range
        askedSensitiveOnly = query.sensitiveOnly
        askedRemoteOnly = query.remoteOnly
        sensitiveOnly = query.sensitiveOnly
        otherDevicesOnly = query.remoteOnly
    }

    mutating func clearAsk() {
        askedKinds = []
        askedRange = .all
        if askedSensitiveOnly { sensitiveOnly = false }
        if askedRemoteOnly { otherDevicesOnly = false }
        askedSensitiveOnly = false
        askedRemoteOnly = false
    }

    /// The date range a search is narrowed to: the chosen filter, else the one Ask found, with the Mac's rules for it.
    func dateWindow(now: Date = .now) -> (cutoff: Date?, before: Date?) {
        let shelf = ShelfFilter(
            hidesSensitive: false, searchActive: true, types: [], sources: [], date: effectiveDateFilter,
            sensitiveOnly: false, now: now
        )
        return (shelf.dateCutoff, shelf.dateBefore)
    }

    /// The oldest timestamp the date lets through.
    func dateCutoff(now: Date = .now) -> Date? {
        dateWindow(now: now).cutoff
    }

    mutating func forget(collections existing: [UUID]) {
        if case let .collection(id) = scope, !existing.contains(id) { scope = .all }
    }

    @MainActor
    static func availableApps(in items: [ClipboardItem]) -> [SourceApp] {
        guard !items.isEmpty else { return [] }
        var tally = SuggestionTally()
        for item in items {
            tally.add(tags: [], bundleID: item.sourceBundleID, appName: item.knownSourceAppName)
        }
        return tally.suggestions(tagLimit: 0, appLimit: 0).allApps
    }
}

enum LibraryChrome {
    /// A regular width narrower than this (an iPad window in Split View or Slide Over) starts with the sidebar hidden
    /// and
    /// the chip row in its place.
    static let sidebarMinimumWidth: CGFloat = 800
    /// A short regular window (such as an iPadOS 26 wide-and-short freeform window) also starts with the sidebar hidden
    /// so the grid keeps full width alongside the chip row.
    static let sidebarMinimumHeight: CGFloat = 500

    static func initialColumns(
        width: CGFloat,
        height: CGFloat = sidebarMinimumHeight
    )
    -> NavigationSplitViewVisibility {
        width < sidebarMinimumWidth || (height > 0 && height < sidebarMinimumHeight) ? .detailOnly : .all
    }

    static func showsChipRow(
        isRegular: Bool, columns: NavigationSplitViewVisibility, isSearching: Bool = false
    )
    -> Bool {
        !isRegular || columns == .detailOnly || isSearching
    }
}
