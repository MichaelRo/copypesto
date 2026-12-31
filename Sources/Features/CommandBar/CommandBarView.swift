// SPDX-License-Identifier: MIT
import PestoCore
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

// swiftlint:disable type_body_length
/// Morphing command bar: pinboard chips at rest, transforms to a search field
/// on ⌘F or when the user starts typing.
struct CommandBarView: View {
    @Environment(\.pestoAccent) var accent
    @Environment(\.layoutDirection) var layoutDirection
    @Environment(AppState.self) var appState: AppState
    @Environment(\.modelContext) var modelContext
    /// The window this bar is in; each publishes its own app chips (`AppState.appChipLists`).
    var host: GridHost = .shelf
    @Query(sort: \Pinboard.sortOrder) var pinboards: [Pinboard]
    @FocusState var searchFocused: Bool
    /// Whether the recent searches are showing. Set from what changes it (focus, the text, the history), not read
    /// from a binding that only runs when something else happens to redraw the bar. It used to work only because
    /// `AppState` republished every second while the shelf was open.
    @State var showsRecentSearches = false
    @State var suppressRecentSearches = false
    @State var recentSearchesFocusTask: Task<Void, Never>?
    @State var focusSearchTask: Task<Void, Never>?
    @State var filterBarHasTrailingOverflow = false
    @State var dismissedTokenHints = false
    @State var highlightedTokenHintIndex = 0
    /// The command bar's width, which sets the Find field's (`ShelfHeight.searchFieldWidth`).
    @State var commandBarWidth: CGFloat = 1512
    @State var searchHistoryEntries: [String] = []
    @AppStorage(Setting.shelfPosition) private var shelfPositionRaw: String
    @AppStorage(Setting.screenSharingPrivacy) private var screenSharingPrivacy: Bool
    @AppStorage(Setting.nsfwMode) var nsfwModeRaw: String
    @AppStorage(Setting.skipSensitiveMedia) var skipSensitiveMedia: Bool
    @AppStorage(Setting.keepsRemoteCopies) var keepsRemoteCopies: Bool
    @AppStorage(Setting.pinnedAppChipBundleIDs) var pinnedAppChipsRaw: String
    @State var suggestionsModel = CommandBarSuggestionsModel()
    @State var appChipHover = AppChipHoverModel()
    /// Bumped by a chip's keyboard action to open that chip's menu.
    @State var openRequests: [String: Int] = [:]
    @State var chipInsertion = ChipInsertionModel()
    @State var chipGeometry = ChipGeometryBox()
    @State var isAllDropTarget = false
    @State var isPinnedDropTarget = false
    @State private var isNewCollectionDropTarget = false
    @State var chipsContentWidth: CGFloat?
    @State var customRangeSingleDay = false
    @State var customStartDate = Date.now
    @State var customEndDate = Date.now

    /// The tag currently selected via `@tag` search syntax, if any.
    var selectedTag: String? {
        guard !(appState.isSearchActive && appState.searchHost != host) else { return nil }
        let q = appState.searchText
        guard q.hasPrefix("@") else { return nil }
        return String(q.dropFirst())
    }

    var isHostVisible: Bool {
        host == .pinnedWindow ? appState.isPinnedWindowVisible : appState.isOverlayVisible
    }

    private var searchHistory: [String] {
        searchHistoryEntries
    }

    var popoverArrowEdge: Edge {
        ShelfPosition(stored: shelfPositionRaw) == .underNotch ? .top : .bottom
    }

    var isSearchActiveHere: Bool {
        appState.isSearchActive(for: host)
    }

    var body: some View {
        HStack(spacing: 8) {
            if isSearchActiveHere {
                // Design board 1b: where you search on the left (today's strip), the field in the middle, every filter
                // on the right; one 28 pt row in the same 46 pt block as the chip strip, so no card moves.
                HStack(spacing: 14) {
                    searchScopeStrip
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .transformAnchorPreference(key: AppChipAnchorKey.self, value: .bounds) { value, anchor in
                            value[Self.scopeViewportAnchorKey] = anchor
                        }
                    HStack(spacing: 8) {
                        searchInput
                            .frame(width: ShelfHeight.searchFieldWidth(shelfWidth: commandBarWidth))
                        searchTrailingButtons
                            .fixedSize()
                    }
                    .layoutPriority(1)
                    filterBarWithAffordance
                }
                .frame(minHeight: ShelfHeight.commandRowHeight)
                .transition(.opacity)
            } else {
                chipsRow
                    .frame(minHeight: ShelfHeight.commandRowHeight)
                    .transition(.opacity)
            }
        }
        .onGeometryChange(for: CGFloat.self, of: \.size.width) { commandBarWidth = $0 }
        .overlayPreferenceValue(AppChipAnchorKey.self) { anchors in
            AppChipHoverPillOverlay(
                model: appChipHover,
                anchors: anchors,
                visibleBoundsAnchor: isSearchActiveHere ? anchors[Self.scopeViewportAnchorKey] : nil,
                isContentCovered: appState.isContentCovered(screenSharingPrivacy: screenSharingPrivacy)
            )
        }
        .animation(Motion.animation(.pestoMove), value: isSearchActiveHere)
        .onChange(of: appState.showsCustomDateRange) { _, shown in
            if !shown, isSearchActiveHere {
                searchFocused = true
            }
        }
        .onChange(of: appChips, initial: true) { appState.appChipLists[host] = appChips }
        .onAppear {
            suggestionsModel.start(appState)
            appState.handleTokenAutocompleteKey[host] = { keyCode in handleTokenHintKey(keyCode) }
        }
        .onDisappear {
            appChipHover.clear()
            resetSearchPopovers(dismissTokens: true)
            appState.handleTokenAutocompleteKey.removeValue(forKey: host)
            suggestionsModel.stop()
        }
        .onChange(of: isHostVisible) { _, visible in
            if visible {
                suggestionsModel.refresh()
                if isSearchActiveHere {
                    focusSearchField()
                }
            } else {
                resetSearchPopovers(dismissTokens: false)
                highlightedTokenHintIndex = 0
            }
        }
        .onChange(of: appState.isContentCovered(screenSharingPrivacy: screenSharingPrivacy)) { _, covered in
            if covered {
                showsRecentSearches = false
                appChipHover.clear()
            }
        }
        .onChange(of: appState.isHistoryLocked) { _, locked in
            if locked {
                resetSearchPopovers(dismissTokens: true)
                searchFocused = false
            } else if isHostVisible, isSearchActiveHere {
                focusSearchField()
            }
            suggestionsModel.refresh()
        }
        .onChange(of: appState.isDragging) { _, dragging in
            if !dragging {
                isAllDropTarget = false
                isPinnedDropTarget = false
                isNewCollectionDropTarget = false
                chipInsertion.clear()
                chipGeometry.resetDrag()
            }
        }
        .onChange(of: isSearchActiveHere) { _, active in
            if active {
                suppressRecentSearches = false
                dismissedTokenHints = false
                focusSearchField()
            } else {
                resetSearchPopovers(dismissTokens: true)
            }
        }
        .onChange(of: appState.searchDateFilter) { _, filter in
            if case .custom = filter {} else {
                appState.showsCustomDateRange = false
            }
        }
    }

    var scrollableChips: some View {
        let creating = appState.isCreatingCollection
        return HStack(spacing: 8) {
            allCollectionChip
            if showsPinnedChip { pinnedCollectionChip }

            ForEach(pinboards) { pinboard in
                PinboardChipView(
                    pinboard: pinboard,
                    isSelected: appState.selectedCollectionID == pinboard.id,
                    onSelect: { appState.selectedCollectionID = pinboard.id },
                    onDuplicate: { duplicatePinboard(pinboard) },
                    onExport: { appState.exportCollection?(pinboard.id) },
                    onSave: { name, symbol, colorHex in
                        let unique = CollectionNaming.uniqueName(
                            name, existing: pinboards.map(\.name), excluding: pinboard.name
                        )
                        appState.attempt("Couldn\u{2019}t save the collection") {
                            try appState.collectionStore(context: modelContext).edit(.edit, [pinboard]) {
                                pinboard.name = unique
                                pinboard.symbolName = symbol
                                pinboard.colorHex = colorHex
                            }
                        }
                    },
                    onDelete: { deletePinboard(pinboard) },
                    onDrop: {
                        let ids = appState.draggingItemIDs
                        if !ids.isEmpty { moveItems(ids: ids, toCollectionID: pinboard.id) }
                    },
                    onMove: { movePinboard(pinboard.id, by: $0) },
                    canMoveLeft: pinboards.first?.id != pinboard.id,
                    canMoveRight: pinboards.last?.id != pinboard.id,
                    chipGeometry: chipGeometry,
                    chipInsertion: chipInsertion,
                    onReorderChip: { reorderPinboard($0, relativeTo: pinboard.id, side: $1) }
                )
                .transition(.scale(scale: 0.85).combined(with: .opacity))
            }

            if appState.isCreatingCollection {
                InlineCollectionCreator(isPresented: Binding(
                    get: { appState.isCreatingCollection }, set: { appState.isCreatingCollection = $0 }
                )) { name, symbol in
                    let next = (pinboards.map(\.sortOrder).max() ?? -1) + 1
                    let new = Pinboard(
                        name: CollectionNaming.uniqueName(name, existing: pinboards.map(\.name)),
                        symbolName: symbol,
                        colorHex: CollectionPalette.nextUnused(used: pinboards.map(\.colorHex)),
                        sortOrder: next,
                        isSmart: false,
                        smartPredicateData: nil,
                        triggerBundleID: nil
                    )
                    addCollection(new)
                    appState.selectedCollectionID = new.id
                }
                .id(Self.creatorID)
                .transition(.scale(scale: 0.85).combined(with: .opacity))
            }

            if !suggestionsModel.suggestions.topTags.isEmpty {
                Divider()
                    .frame(height: 14)
                    .padding(.horizontal, 2)
                ForEach(suggestionsModel.suggestions.topTags, id: \.self) { tag in
                    tagChip(tag)
                }
            }
        }
        .animation(Motion.animation(.pestoMove), value: creating)
        .animation(Motion.animation(.pestoPop), value: pinboards.map(\.id))
        .animation(Motion.animation(.pestoQuick), value: appState.draggingPinboardID)
        .onChange(of: appState.draggingPinboardID) { _, id in
            if id == nil {
                chipGeometry.resetDrag()
                chipInsertion.clear()
            }
        }
        .coordinateSpace(name: ChipFramesKey.space)
        .onPreferenceChange(ChipFramesKey.self) { chipGeometry.frames = $0 }
        .background { chipRowDropLayer }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Collections and filters")
    }

    var rightToolbar: some View {
        HStack(spacing: 4) {
            Button {
                appState.activateSearch(for: host)
            } label: {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 13))
                    .modifier(SearchGlyphTarget())
                    .pestoQuiet()
            }
            .modifier(SearchButtonStyle())
            .help("Search (⌘F)")
            .accessibilityLabel("Search")
            .accessibilityIdentifier(AccessibilityID.searchButton)

            let newCollectionHighlighted = isNewCollectionDropTarget
                && appState.isDragging && appState.draggingItemID != nil && appState.draggingPinboardID == nil
            Button {
                guard !appState.isCreatingCollection else { return }
                withAnimation(Motion.animation()) { appState.isCreatingCollection = true }
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 13))
                    .modifier(SearchGlyphTarget())
                    .pestoQuiet()
            }
            .modifier(SearchButtonStyle())
            .background(Capsule(style: .circular).fill(
                accent.opacity(newCollectionHighlighted ? DragVisualTokens.targetFillOpacity : 0)
            ))
            .overlay {
                if newCollectionHighlighted {
                    Capsule(style: .circular).strokeBorder(accent, lineWidth: DragVisualTokens.targetBorderWidth)
                }
            }
            .scaleEffect(newCollectionHighlighted && !Motion.reduceMotion ? DragVisualTokens.targetScale : 1)
            .animation(Motion.animation(.pestoQuick), value: newCollectionHighlighted)
            .onDrop(
                of: [UTType(exportedAs: DragTypes.clipIDType)],
                delegate: ClipOnlyDropDelegate(
                    appState: appState,
                    isTargeted: $isNewCollectionDropTarget,
                    onDrop: dropOnNewCollection
                )
            )
            .contextMenu {
                Button("Import Collection\u{2026}") { appState.importCollection?() }
            }
            .help("New collection")
            .accessibilityLabel("New collection")
            .accessibilityIdentifier(AccessibilityID.newCollectionButton)

            ShelfWindowButtons()
        }
        .padding(.leading, 6)
    }

    private func focusSearchField() {
        focusSearchTask?.cancel()
        SearchFieldCaret.arm(for: host)
        searchFocused = true
        focusSearchTask = Task {
            try? await Task.sleep(for: .milliseconds(40))
            guard !Task.isCancelled, isSearchActiveHere, searchFocused, !appState.isHistoryLocked,
                  !appState.isEditingCollection else { return }
            SearchFieldCaret.placeAtEnd(for: host, expectedText: appState.searchText)
        }
    }

    private func tagChip(_ tag: String) -> some View {
        let isSelected = selectedTag?.lowercased() == tag.lowercased()
        return PestoChip(
            label: "@\(tag)",
            tint: TagColor.color(for: tag),
            isActive: isSelected,
            helpText: String(localized: "Filter by tag: \(tag)")
        ) {
            appState.cancelAsk()
            if isSelected {
                appState.searchText = ""
            } else {
                appState.deactivateSearch(clearingText: false)
                appState.searchText = "@\(tag)"
            }
        }
        .accessibilityIdentifier(AccessibilityID.tagChip(tag))
    }

    // MARK: - Filter bar

    /// One filter chip: what it shows, what it does and how it is spoken. The bar draws them and Tab walks them.
    struct FilterEntry {
        let id: String
        let label: String
        /// What a test and VoiceOver find the chip by when its label changes with its state.
        var identifier: String?
        var icon: String?
        var iconImage: NSImage?
        var spoken: String?
        var help: String?
        let isActive: Bool
        var menu: [PopUpMenuItem]?
        let toggle: () -> Void
    }

    private var typeEntries: [FilterEntry] {
        ClipboardType.allCases.map { type in
            let rawType = type.rawValue
            let (label, icon) = type.presentation
            return FilterEntry(
                id: "type-\(rawType)", label: label, icon: icon, isActive: appState.searchTypeFilter.contains(rawType)
            ) {
                if appState.searchTypeFilter.contains(rawType) {
                    appState.searchTypeFilter.remove(rawType)
                } else {
                    appState.searchTypeFilter.insert(rawType)
                }
            }
        }
    }

    /// Every chip in the order Tab walks them.
    var allFilterEntries: [FilterEntry] {
        typeEntries + [formatEntry] + dayEntries + [whenMoreEntry] + (fromEntry.map { [$0] } ?? []) + [sensitiveEntry] +
            remoteEntries +
            hiddenEntries
    }

    var filterBar: some View {
        let entries = allFilterEntries
        let indexOf = Dictionary(entries.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first })
        /// One row: the groups are told apart by a thin divider, and named for VoiceOver (a sighted person reads the
        /// chips themselves).
        func group(_ caption: LocalizedStringKey, id: String, _ group: [FilterEntry]) -> some View {
            HStack(spacing: 4) {
                ForEach(group, id: \.id) { entry in
                    filterChip(entry, hasCursor: appState.filterChipCursor == indexOf[entry.id])
                        .id(entry.id)
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(caption)
            .accessibilityIdentifier(AccessibilityID.filterGroup(id))
        }
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(alignment: .center, spacing: 10) {
                group("Kind", id: "Kind", typeEntries)

                filterGroupDivider
                group("Format", id: "Format", [formatEntry])

                filterGroupDivider
                group("When", id: "When", dayEntries + [whenMoreEntry])

                if let fromEntry {
                    filterGroupDivider
                    group("From", id: "From", [fromEntry])
                }

                filterGroupDivider
                group("Other", id: "Other", [sensitiveEntry] + remoteEntries + hiddenEntries)
                    .id("filter-bar-tail")
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 3) // room for the keyboard ring the scroll view clipped; taken back below
        }
        .padding(.vertical, -3)
        .onScrollGeometryChange(for: Bool.self) { geo in
            geo.contentSize.width > geo.containerSize.width + 6
                && geo.contentOffset.x + geo.containerSize.width < geo.contentSize.width - 6
        } action: { _, hasOverflow in
            filterBarHasTrailingOverflow = hasOverflow
        }
        .onChange(of: entries.map(\.id)) { _, _ in registerFilterChipActions() }
        .onChange(of: appState.noResultsAdvice) { _, _ in registerFilterChipActions() }
        .onAppear { registerFilterChipActions() }
    }

    private var filterGroupDivider: some View {
        Divider().frame(height: 16).accessibilityHidden(true)
    }

    private var searchInput: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass")
                .pestoQuiet()
            filterTokens

            TextField("Search clips…", text: Binding(
                get: { appState.searchText },
                set: {
                    appState.cancelAsk()
                    appState.searchText = $0
                }
            ))
            .accessibilityIdentifier(AccessibilityID.searchField)
            .textFieldStyle(.plain)
            .focused($searchFocused)
            .task {
                searchHistoryEntries = SearchHistoryStore.shared.load()
                // The field is inserted in the same update that flips isSearchActive; focusing in that pass
                // finds no field, so wait a beat. Never re-focus when already focused (re-selects typed text on macOS
                // 15, M2).
                try? await Task.sleep(for: .milliseconds(60))
                guard !Task.isCancelled, isSearchActiveHere else { return }
                if !searchFocused {
                    SearchFieldCaret.arm(for: host)
                    searchFocused = true
                }
                try? await Task.sleep(for: .milliseconds(40))
                guard !Task.isCancelled, isSearchActiveHere, searchFocused, !appState.isHistoryLocked,
                      !appState.isEditingCollection else { return }
                SearchFieldCaret.placeAtEnd(for: host, expectedText: appState.searchText)
                try? await Task.sleep(for: .milliseconds(110))
                guard !Task.isCancelled, isSearchActiveHere else { return }
                refreshRecentSearches()
            }
            .onSubmit { saveToHistory(appState.searchText) }
            .onChange(of: searchFocused) { _, focused in
                recentSearchesFocusTask?.cancel()
                recentSearchesFocusTask = nil
                guard focused else {
                    SearchFieldCaret.disarm(for: host)
                    return refreshRecentSearches()
                }
                // A popover asked for before its field is in a window is dropped, and asking again with the same
                // value does nothing, so it is turned on only once the field has had a moment to attach.
                recentSearchesFocusTask = Task {
                    try? await Task.sleep(for: .milliseconds(150))
                    guard !Task.isCancelled, isSearchActiveHere, searchFocused else { return }
                    refreshRecentSearches()
                }
            }
            .onChange(of: appState.searchText) { oldValue, newValue in
                if appState.programmaticSearchText != nil, newValue != appState.programmaticSearchText {
                    appState.programmaticSearchText = nil
                }
                if !oldValue.isEmpty, newValue.isEmpty {
                    suppressRecentSearches = true
                }
                dismissedTokenHints = false
                highlightedTokenHintIndex = 0
                refreshRecentSearches()
            }
            .onReceive(NotificationCenter.default.publisher(for: SearchHistoryStore.didChangeNotification)) { _ in
                searchHistoryEntries = SearchHistoryStore.shared.load()
                refreshRecentSearches()
            }
            .popover(
                isPresented: Binding(
                    get: { showsRecentSearches || (searchFocused && !dismissedTokenHints && !activeTokenHints.isEmpty)
                    },
                    set: searchPopoverChanged
                ),
                arrowEdge: popoverArrowEdge
            ) {
                let hints = activeTokenHints
                searchPopoverContent(
                    hints: hints,
                    highlightedIndex: min(highlightedTokenHintIndex, max(0, hints.count - 1)),
                    history: searchHistory,
                    onSelectHint: { selectTokenHint($0) },
                    dismissRecent: { showsRecentSearches = false }
                )
            }

            if !appState.searchText.isEmpty {
                Button {
                    appState.cancelAsk()
                    appState.searchText = ""
                    appState.lastAsk = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .pestoQuiet()
                        .pestoHitTarget()
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
                .accessibilityIdentifier(AccessibilityID.searchClearButton)
            }
        }
        // The command row's 28 pt (ShelfHeight.commandRowHeight), the same as the chip strip's row, so Find moves no
        // card.
        .font(.title3)
        .frame(height: ShelfHeight.commandRowHeight)
        .padding(.horizontal, 10)
        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AccessibilityID.searchFieldFrame)
    }
}

// swiftlint:enable type_body_length
