// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// The Find bar's two side zones (design board 1b): on the left where you search (collections, then apps), on the
/// right every filter; each scrolls on its own and fades at its trailing edge, where it runs out of room.
extension CommandBarView {
    var searchScopeStrip: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    scrollableChips
                    if !appChips.isEmpty { pinnedAppChips }
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 3) // room for focus ring, drop-target lift, and capsule end caps; taken back below
            }
            .mask(Self.edgeFade(leading: false))
            .padding(.horizontal, -6)
            .padding(.vertical, -3)
            .onChange(of: appState.selectedCollectionID) { scrollToSelection(proxy) }
            .onChange(of: appState.showPinnedOnly) { scrollToSelection(proxy) }
            .onChange(of: appState.appChipFilter, initial: true) { oldFilter, filter in
                let added = filter.subtracting(oldFilter)
                let targetID = appChips.first(where: { added.contains($0.bundleID) })?.bundleID
                    ?? appChips.first(where: { filter.contains($0.bundleID) })?.bundleID
                if let targetID {
                    scroll(to: AppChipsRow.scrollID(targetID), in: proxy, anchor: .center)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Collections and apps")
    }

    /// The chosen filters, shown as tokens in the field so they stay in view when their chips scroll away.
    var activeFilterTokens: [FilterEntry] {
        allFilterEntries.filter(\.isActive)
    }

    /// The chosen filters as tokens at the start of the field; a press takes one off.
    var filterTokens: some View {
        ForEach(activeFilterTokens, id: \.id) { entry in
            Button(action: entry.toggle) {
                HStack(spacing: 3) {
                    Text(entry.label)
                    Image(systemName: "xmark").imageScale(.small)
                }
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .foregroundStyle(accent)
                .background(accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Remove filter \(entry.spoken ?? entry.label)"))
        }
    }

    /// Search filter bar with a non-blocking trailing scroll affordance chevron when chips overflow past the trailing
    /// edge (UX-4). Auto-scrolls active Format / From chips into view when the search box widens for `Ask ⌘↩`.
    var filterBarWithAffordance: some View {
        ScrollViewReader { proxy in
            filterBar
                .mask(Self.edgeFade(leading: false))
                .frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .trailing) {
                    if filterBarHasTrailingOverflow {
                        Image(systemName: "chevron.forward")
                            .font(.caption2.weight(.semibold))
                            .pestoQuiet()
                            .frame(width: 18, height: 22)
                            .adaptiveMaterialBackground(in: Capsule())
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
                .onChange(of: selectedTag) { _, tag in
                    if tag != nil {
                        proxy.scrollTo(Self.formatID, anchor: .center)
                    } else if let firstID = allFilterEntries.first?.id {
                        proxy.scrollTo(firstID, anchor: .leading)
                    }
                }
                .onChange(of: appState.searchSourceFilter) { _, sources in
                    if !sources.isEmpty {
                        proxy.scrollTo(Self.fromID, anchor: .center)
                    }
                }
        }
    }

    /// Matching `@` filter token suggestions while the person is actively typing an `@` token in the search field.
    var activeTokenHints: [SearchTokenHint] {
        guard isSearchActiveHere, !appState.isHistoryLocked else { return [] }
        return SearchTokenParser.autocompleteHints(
            for: appState.searchText,
            userTags: suggestionsModel.suggestions.topTags
        )
    }

    @ViewBuilder
    func searchPopoverContent(
        hints: [SearchTokenHint],
        highlightedIndex: Int,
        history: [String],
        onSelectHint: @escaping (SearchTokenHint) -> Void,
        dismissRecent: @escaping () -> Void
    )
    -> some View {
        if !hints.isEmpty {
            SearchTokenSuggestionsList(
                hints: hints,
                highlightedIndex: highlightedIndex,
                onSelect: onSelectHint
            )
        } else {
            RecentSearchesList(queries: history) { query in
                appState.cancelAsk()
                appState.searchText = query
                dismissRecent()
            }
        }
    }

    /// Dismissing the popover marks it closed so it stays dismissed during the current typing pass.
    func searchPopoverChanged(_ isShowing: Bool) {
        if !isShowing {
            showsRecentSearches = false
            if !activeTokenHints.isEmpty { dismissedTokenHints = true }
        }
    }

    func refreshRecentSearches() {
        let offered = isSearchActiveHere && !suppressRecentSearches
            && appState.offersRecentSearches(searchFocused, history: searchHistoryEntries)
        if offered != showsRecentSearches { showsRecentSearches = offered }
    }

    func ask() async {
        saveToHistory(appState.searchText)
        await appState.askPesto()
    }

    var searchTrailingButtons: some View {
        HStack(spacing: 8) {
            if appState.offersAsk || appState.isAsking {
                AskButton(
                    isQuestion: AskHeuristic.looksLikeQuestion(appState.searchText),
                    isAsking: appState.isAsking
                ) {
                    Task { await ask() }
                }
            } else if let feedback = appState.askFeedback {
                Text(feedback)
                    .font(.caption)
                    .pestoQuiet()
                    .lineLimit(1)
                    .transition(.opacity)
            }

            Button("Cancel") { deactivateSearch() }
                .pestoQuiet()
                .font(.subheadline)
                .accessibilityIdentifier(AccessibilityID.searchCancelButton)
        }
    }

    func resetSearchPopovers(dismissTokens: Bool) {
        focusSearchTask?.cancel()
        focusSearchTask = nil
        recentSearchesFocusTask?.cancel()
        recentSearchesFocusTask = nil
        SearchFieldCaret.disarm(for: host)
        searchFocused = false
        showsRecentSearches = false
        suppressRecentSearches = false
        dismissedTokenHints = dismissTokens
    }

    func deactivateSearch() {
        resetSearchPopovers(dismissTokens: true)
        saveToHistory(appState.searchText)
        appState.deactivateSearch(clearingText: true)
    }

    func saveToHistory(_ query: String) {
        guard appState.shouldRecordSearchQuery(query) else { return }
        searchHistoryEntries = SearchHistoryStore.shared.record(query)
    }

    func selectTokenHint(_ hint: SearchTokenHint) {
        appState.cancelAsk()
        appState.searchText = SearchTokenParser.applying(hint, to: appState.searchText)
        highlightedTokenHintIndex = 0
        SearchFieldCaret.arm(for: host)
        searchFocused = true
        focusSearchTask?.cancel()
        focusSearchTask = Task {
            try? await Task.sleep(for: .milliseconds(40))
            guard !Task.isCancelled, isSearchActiveHere, searchFocused, !appState.isEditingCollection else { return }
            SearchFieldCaret.placeAtEnd(for: host, expectedText: appState.searchText)
        }
    }

    func handleTokenHintKey(_ keyCode: UInt16) -> Bool {
        let hints = activeTokenHints
        guard searchFocused, !dismissedTokenHints, !hints.isEmpty else { return false }
        switch keyCode {
        case 125: // Down
            highlightedTokenHintIndex = (highlightedTokenHintIndex + 1) % hints.count
            return true
        case 126: // Up
            highlightedTokenHintIndex = (highlightedTokenHintIndex - 1 + hints.count) % hints.count
            return true
        case 36, 48: // Return, Tab
            selectTokenHint(hints[min(highlightedTokenHintIndex, hints.count - 1)])
            return true
        case 53: // Esc
            dismissedTokenHints = true
            return true
        default:
            return false
        }
    }

    /// Hands the keyboard the chips as they are now, so Tab and Return can act on them (`AppState.filterChipActions`).
    func registerFilterChipActions() {
        let entries = allFilterEntries
        let actions = entries.map { entry in
            FilterChipAction(
                spokenName: entry.spoken ?? entry.label,
                isActive: { [appState] in currentlyActive(entry.id, appState: appState) },
                toggle: entry.toggle
            )
        } + [appState.noResultsChipAction()].compactMap(\.self)
        appState.filterChipActions = actions
        appState.filterChipCursor = FilterChipCursor.kept(appState.filterChipCursor, count: actions.count)
    }

    /// A chip's state read when it is spoken, after its toggle ran (the entry's own `isActive` is a snapshot).
    private func currentlyActive(_ id: String, appState: AppState) -> Bool {
        switch id {
        case "sensitive": appState.searchSensitiveOnly
        case "remote": appState.searchRemoteOnly
        case "hidden": appState.showHiddenNSFW
        case let id where id.hasPrefix("type-"): appState.searchTypeFilter.contains(String(id.dropFirst(5)))
        case Self.fromID: !appState.searchSourceFilter.isEmpty
        case Self.formatID: formatEntry.isActive
        case "date-today": appState.searchDateFilter == .today
        case "date-yesterday": appState.searchDateFilter == .yesterday
        case Self.whenMoreID: ![SearchDateFilter.all, .today, .yesterday].contains(appState.searchDateFilter)
        case let id where id.hasPrefix("app-"): appState.searchSourceFilter.contains(String(id.dropFirst(4)))
        default: false
        }
    }

    func filterChip(_ entry: FilterEntry, hasCursor: Bool) -> some View {
        let isWhenMore = entry.id == Self.whenMoreID
        return PestoChip(
            label: entry.label, icon: entry.icon, iconImage: entry.iconImage, isActive: entry.isActive,
            hasKeyboardCursor: hasCursor, helpText: entry.help ?? "",
            menuItems: entry.menu, openRequest: openRequests[entry.id] ?? 0, action: entry.toggle
        )
        .accessibilityLabel(entry.spoken ?? entry.label)
        .accessibilityIdentifier(AccessibilityID.filterChip(entry.identifier ?? entry.label))
        .popover(
            isPresented: Binding(
                get: { isWhenMore && appState.showsCustomDateRange },
                set: { shown in if !shown { appState.showsCustomDateRange = false } }
            ),
            arrowEdge: popoverArrowEdge
        ) {
            customDateRangePopover
        }
    }

    /// A mask that fades the last 12% of a strip at one edge.
    static func edgeFade(leading: Bool) -> LinearGradient {
        LinearGradient(
            stops: [
                .init(color: .black, location: 0),
                .init(color: .black, location: 0.88),
                .init(color: .clear, location: 1)
            ],
            startPoint: leading ? .trailing : .leading, endPoint: leading ? .leading : .trailing
        )
    }
}
