// SPDX-License-Identifier: MIT
import PestoCore
import SwiftData
import SwiftUI
import UIKit

/// The clips of the chosen scope as Pesto cards on the theme's ground, filtered in place by the search text on the
/// history index. Only the cards on screen are built, so only their sealed previews are opened.
struct LibraryGrid: View {
    let store: HistoryStore
    let showsChipRow: Bool
    var showsScopeChips = true

    @Environment(MobileAppState.self) private var appState
    @Environment(LibraryModel.self) private var library
    @Environment(LibraryCommandRouter.self) private var commandRouter: LibraryCommandRouter?
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.pestoSurface) private var ground
    @Query(sort: \Pinboard.sortOrder) private var collections: [Pinboard]
    @State private var rowWidth: CGFloat = 0
    @State private var commandOwner = UUID()
    @FocusState private var focusedClip: UUID?
    /// The minute the cards' ages are read at. A `TimelineView` around the grid kept the grid from drawing any change
    /// until its next tick (an edited card kept its old text), so one task moves this instead.
    @State private var minute = Date.now
    @State private var byMeaning: [UUID] = []
    @State private var listing = LibraryListing.Result(ids: [], animates: false)
    @State private var hasListed = false
    @State private var handledSyncRevision = 0
    @State private var suppressNextMoveAnimation = false
    @State private var debouncedQuery = ""
    @State private var hasRestoredPosition = false
    @State private var listedScope: LibraryScope?
    @State private var wasSearching = false
    @State private var wasEmpty = false
    @State private var scrollToTopToken = 0
    @State private var ranking = SemanticRanking()
    @AppStorage(Setting.nsfwMode) private var nsfwModeRaw: String
    @AppStorage(Setting.skipSensitiveMedia) private var skipSensitiveMedia: Bool
    @AppStorage(Setting.lockedCollections) private var lockedCollectionsStored: String
    @AppStorage(Setting.dismissedSnippetHint) private var dismissedSnippetHint: Bool

    var body: some View {
        let ids = listing.ids
        let count = CardGridLayout.columnCount(
            width: rowWidth,
            isAccessibilitySize: typeSize.isAccessibilitySize,
            isNarrowExtraLarge: typeSize >= .xxxLarge
        )
        let cardWidth = CardGridLayout.cardWidth(rowWidth: rowWidth, columns: count)
        let showsChips = showsChipRow && (!store.items.isEmpty || !collections.isEmpty || library.isSearching)
        let displayedScope = listedScope ?? library.filter.scope
        VStack(spacing: 0) {
            if showsChips {
                LibraryChipRow(showsScopes: showsScopeChips)
                    .padding(.vertical, 6)
                    .background(ground)
                    .contentShape(.rect)
            }
            ScrollViewReader { scrollProxy in
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        Color.clear.frame(height: 0).id("library-grid-top")
                        VStack(alignment: .leading, spacing: 14) {
                            if !appState.storeIsOnDisk { notSavedBanner }
                            if showsSnippetPlaceholderHint(for: displayedScope), !ids.isEmpty {
                                snippetPlaceholderHint
                            }
                            grid(ids, columns: count, cardWidth: cardWidth, displayedScope: displayedScope)
                                .environment(\.cardClock, minute)
                                .environment(\.peerDeviceNames, appState.peerDeviceNames)
                                .environment(\.sourceAppCatalog, appState.sourceApps)
                        }
                        .transaction(value: listedScope) { $0.animation = nil }
                    }
                    .padding(.top, 8)
                    .padding(.bottom, 32)
                }
                .accessibilityIdentifier(MobileAccessibilityID.clipScrollView)
                .softBottomScrollEdge()
                .onScrollGeometryChange(
                    for: Bool.self,
                    of: { $0.contentOffset.y > 40 },
                    action: { _, isDown in library.isScrolledDown = isDown }
                )
                .onScrollPhaseChange { _, phase in
                    let scrolling = phase != .idle
                    ScrollDecodeLimiter.shared.setScrolling(scrolling)
                    if scrolling { ActivityGate.shared.noteActivity() }
                }
                .scrollDismissesKeyboard(.immediately)
                .onChange(of: listedScope) { oldScope, newScope in
                    guard oldScope != nil, oldScope != newScope else { return }
                    library.draggingClipID = nil
                    scrollProxy.scrollTo("library-grid-top", anchor: .top)
                }
                .onChange(of: scrollToTopToken) { _, _ in
                    scrollProxy.scrollTo("library-grid-top", anchor: .top)
                }
                .onChange(of: library.scrollToTopRequest) { _, _ in
                    scrollProxy.scrollTo("library-grid-top", anchor: .top)
                }
                .onChange(of: rowWidth > 0 && !listing.ids.isEmpty, initial: true) { _, ready in
                    if ready { restoreScrollAnchorIfNeeded(using: scrollProxy) }
                }
            }
            .refreshable {
                await SyncExchange.onPull(appState.sync)
                library.resort()
            }
            .overlay {
                if let locked = lockedScope(for: displayedScope) {
                    LockedCollectionView(collectionID: locked)
                } else if appState.isBootstrapping, store.items.isEmpty {
                    ProgressView()
                } else {
                    LibraryEmptyState(
                        isEmpty: hasListed && ids.isEmpty,
                        hasClips: !store.items.isEmpty,
                        scope: displayedScope
                    )
                }
                #if DEBUG || PESTO_TEST_HOOKS
                if RuntimeConfiguration.current.mode == .uiTest, !appState.isBootstrapping, hasListed, !ids.isEmpty {
                    Color.clear
                        .frame(width: 1, height: 1)
                        .allowsHitTesting(false)
                        .accessibilityElement()
                        .accessibilityIdentifier(MobileAccessibilityID.benchReady)
                        .accessibilityValue("\(ids.count)")
                }
                if let report = appState.keyboardBenchReport {
                    Color.clear
                        .frame(width: 1, height: 1)
                        .allowsHitTesting(false)
                        .accessibilityElement()
                        .accessibilityIdentifier(MobileAccessibilityID.keyboardBenchSummary)
                        .accessibilityLabel(report)
                }
                #endif
            }
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if library.isSelecting {
                MobileSelectionBar(collections: collections, listing: listing)
            }
        }
        .background(ground.ignoresSafeArea())
        .background { CopyFeedbackBridge() }
        .onChange(of: listingKey, initial: true) { _, key in relist(key) }
        .task(id: library.query) {
            let next = library.query
            if next.isEmpty || !hasListed || LaunchMode.current == .hostedTests {
                debouncedQuery = next
                return
            }
            try? await Task.sleep(for: .milliseconds(55))
            guard !Task.isCancelled else { return }
            debouncedQuery = next
        }
        .onChange(of: appState.explicitAddRevision) { _, _ in
            library.resort()
            scrollToTopToken &+= 1
        }
        .libraryBanners()
        .task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                minute = .now
            }
        }
        .task(id: library.query) { await updateMeaningMatches() }
        .modifier(LibraryExternalDropModifier(
            isHistoryLocked: appState.isHistoryLocked,
            isLocked: { lockedScope(for: library.filter.scope) != nil || appState.isHistoryLockedNow() },
            targetCollectionName: targetCollectionName,
            onDrop: handleExternalDrop
        ))
        .onChange(of: scenePhase) { _, phase in
            if phase != .active { library.draggingClipID = nil }
        }
        .onKeyPress(.escape) {
            guard library.isSearching,
                  library.openClipID == nil,
                  !LibraryQuickCopy.hasModalPresentation(library: library, appState: appState) else { return .ignored }
            library.isSearching = false
            return .handled
        }
        .focusedSceneValue(\.listCommands, listCommandActions)
        .onAppear { commandRouter?.register(listCommandActions, owner: commandOwner) }
        .onChange(of: commandRouterSyncKey) { _, _ in
            commandRouter?.register(listCommandActions, owner: commandOwner)
        }
        .onDisappear {
            library.draggingClipID = nil
            ScrollDecodeLimiter.shared.setScrolling(false)
            commandRouter?.unregister(owner: commandOwner)
        }
    }

    private func visibleCollectionBadgesByID(for scope: LibraryScope) -> [UUID: CardCollectionBadge] {
        let viewedStaticID: UUID? = if case let .collection(id) = scope,
                                       let board = collections.first(where: { $0.id == id }),
                                       !board.isSmart
        {
            id
        } else {
            nil
        }
        let locked = LockedCollections.ids(from: lockedCollectionsStored)
        var badges: [UUID: CardCollectionBadge] = [:]
        badges.reserveCapacity(collections.count)
        for board in collections where board.id != viewedStaticID && !locked.contains(board.id) {
            badges[board.id] = CardCollectionBadge(symbol: board.symbolName, name: board.name)
        }
        return badges
    }

    private func grid(
        _ ids: [UUID],
        columns count: Int,
        cardWidth: CGFloat,
        displayedScope: LibraryScope
    )
    -> some View {
        let animatesChange = listing.animates
        let columns = Array(repeating: GridItem(.flexible(), spacing: CardGridLayout.spacing), count: count)
        let compactHeight = CardMetrics.compactLibraryHeight(width: cardWidth, typeSize: typeSize)
        let cardHeight = compactHeight ?? CardGridLayout.cardHeight(forWidth: cardWidth)
        let reorderableCollection = reorderableCollectionID
        let badgesByID = visibleCollectionBadgesByID(for: displayedScope)
        let currentNSFWMode = NSFWMode(rawValue: nsfwModeRaw) ?? .blur
        return LazyVGrid(columns: columns, spacing: CardGridLayout.spacing) {
            ForEach(ids, id: \.self) { id in
                if let item = store.item(for: id) {
                    SelectionAwareCard(
                        item: item, width: cardWidth, height: compactHeight,
                        collections: collections,
                        isFocused: focusedClip == id,
                        collectionBadge: item.collectionID.flatMap { badgesByID[$0] },
                        nsfwMode: currentNSFWMode,
                        revision: ClipCard.Revision(item)
                    )
                    .modifier(CollectionClipDropTarget(
                        collectionID: reorderableCollection, itemID: id, width: cardWidth, listing: listing
                    ))
                    .focusable()
                    .focused($focusedClip, equals: id)
                    .focusEffectDisabled()
                    .id(id)
                    .transition(.opacity.combined(with: .scale(scale: 0.96)))
                }
            }
        }
        .background {
            HorizontalSelectAttachment(
                isEnabled: library.isSelecting,
                itemCount: ids.count, columns: count,
                cardWidth: cardWidth, cardHeight: cardHeight,
                visibleIDs: ids, library: library
            )
        }
        // A hardware keyboard's arrows move the focused card; Return copies it (`ClipCard`). At an edge the key is
        // left to the system.
        .onKeyPress(keys: [.upArrow, .downArrow, .leftArrow, .rightArrow]) { press in
            handleArrowKey(press.key, ids: ids, columns: count)
        }
        .onKeyPress(.return) { handleReturnKey() }
        .onKeyPress(.space) {
            guard let current = focusedClip, !library.isSelecting else { return .ignored }
            library.open(current)
            return .handled
        }
        .transaction(value: ids) { transaction in
            transaction.animation = animatesChange && !suppressNextMoveAnimation ? Motion.animation(.pestoMove) : nil
        }
        .padding(.horizontal, CardGridLayout.margin)
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width - CardGridLayout.margin * 2
        } action: { width in
            rowWidth = width
        }
        .accessibilityIdentifier(MobileAccessibilityID.clipGrid)
    }

    private func handleArrowKey(_ key: KeyEquivalent, ids: [UUID], columns count: Int) -> KeyPress.Result {
        let direction = GridFocusMove.direction(of: key, layout: layoutDirection)
        guard let current = focusedClip, let index = ids.firstIndex(of: current), let direction else {
            return .ignored
        }
        guard let next = GridFocusMove.target(from: index, count: ids.count, columns: count, moving: direction) else {
            return .ignored
        }
        focusedClip = ids[next]
        return .handled
    }

    private func handleReturnKey() -> KeyPress.Result {
        guard let current = focusedClip, let item = store.item(for: current) else { return .ignored }
        if library.isSelecting {
            library.toggleSelection(current)
        } else {
            Task {
                guard await appState.copyAsync(item) else { return }
                library.didCopy(item.id)
                Announcer.announce(String(localized: "Copied"))
            }
        }
        return .handled
    }

    private var reorderableCollectionID: UUID? {
        guard let id = library.collectionIDForReordering,
              collections.contains(where: { $0.id == id && !$0.isSmart }),
              !LockedCollections.ids(from: lockedCollectionsStored).contains(id) else { return nil }
        return id
    }

    /// The collection on screen when it is locked on this device and not opened (ADR 0003).
    private func lockedScope(for scope: LibraryScope) -> UUID? {
        guard case let .collection(id) = scope else { return nil }
        let lock = appState.secretReveal.collectionLock(locked: lockedCollectionsStored)
        return lock.isLocked(id) && !lock.isOpen(id) ? id : nil
    }

    private var lockedScope: UUID? {
        lockedScope(for: listedScope ?? library.filter.scope)
    }

    private var targetCollectionName: String? {
        guard let id = library.targetCollectionID(in: collections) else { return nil }
        return collections.first(where: { $0.id == id })?.name
    }

    private func handleExternalDrop(_ providers: [NSItemProvider]) -> Bool {
        guard !ClipDrag.isOwnDrag(providers),
              !ItemProviderCapture.isConcealed(providers),
              lockedScope(for: library.filter.scope) == nil,
              !appState.isHistoryLockedNow() else { return false }
        Task { await appState.add(from: providers, method: .drop, into: library.targetCollectionID(in: collections)) }
        return true
    }

    private var listingKey: LibraryListing.Key {
        let hideNSFW = skipSensitiveMedia || (NSFWMode(rawValue: nsfwModeRaw) == .hide
            && !(library.isSearching && library.filter.sensitiveOnly))
        let smartRulesReady = if case let .collection(id) = library.filter.scope,
                                 let board = collections.first(where: { $0.id == id }),
                                 board.isSmart
        {
            board.smartPredicateData != nil
        } else {
            true
        }
        return LibraryListing.Key(
            revision: store.revision, query: debouncedQuery, filter: library.filter, isSearching: library.isSearching,
            orderVersion: library.orderVersion, textEdits: appState.textEdits, byMeaning: byMeaning,
            hidesSensitive: hideNSFW,
            smartRule: smartRulesReady ? smartBoard(for: library.filter.scope)?.smartPredicateData : Data(),
            collectionLock: appState.secretReveal.collectionLock(locked: lockedCollectionsStored)
        )
    }

    private func relist(_ key: LibraryListing.Key) {
        let syncRev = store.syncRevision
        suppressNextMoveAnimation = syncRev != handledSyncRevision
        handledSyncRevision = syncRev
        let previousFirst = listing.ids.first
        listing = HangDiagnostics.measure("libraryRelist") {
            LibraryListing.list(key, in: store, order: library.order, smartRule: smartRule)
        }
        library.visibleResultCount = listing.ids.count
        library.visibleResultIDs = listing.ids
        hasListed = true
        pruneSelection(for: key)
        let scopeChanged = listedScope.map { $0 != key.filter.scope } ?? false
        let exitedSearch = wasSearching && !key.isSearching
        let becamePopulated = wasEmpty && !listing.ids.isEmpty
        listedScope = key.filter.scope
        wasSearching = key.isSearching
        wasEmpty = listing.ids.isEmpty
        if scopeChanged || exitedSearch || becamePopulated {
            suppressNextMoveAnimation = true
            scrollToTopToken &+= 1
        } else if !library.isScrolledDown, let newFirst = listing.ids.first, previousFirst != nil,
                  newFirst != previousFirst
        {
            scrollToTopToken &+= 1
        }
    }
}

private extension LibraryGrid {
    func restoreScrollAnchorIfNeeded(using scrollProxy: ScrollViewProxy) {
        guard !hasRestoredPosition else { return }
        hasRestoredPosition = true
        guard let anchor = library.scrollAnchor else { return }
        let targetScope = listedScope
        Task { @MainActor in
            guard listedScope == targetScope, library.scrollAnchor == anchor else { return }
            scrollProxy.scrollTo(anchor.id, anchor: .top)
        }
    }

    func pruneSelection(for key: LibraryListing.Key) {
        guard !library.selectedClipIDs.isEmpty else { return }
        let activeCollectionID: UUID? = if case let .collection(id) = key.filter.scope { id } else { nil }
        let kept = library.selectedClipIDs.filter { id in
            guard let item = store.item(for: id), !item.isDeleted else { return false }
            return key.collectionLock.admits(collectionID: item.collectionID, in: activeCollectionID)
        }
        if kept.count != library.selectedClipIDs.count { library.selectedClipIDs = kept }
    }

    func updateMeaningMatches() async {
        let query = library.query.trimmingCharacters(in: .whitespaces)
        guard SemanticSearch.asksForMeaning(query) else { byMeaning = []
            return
        }
        try? await Task.sleep(for: SemanticSearch.typingPause)
        guard !Task.isCancelled, let container = appState.historyContainer else { return }
        let found = await ranking.matches(for: query, revision: store.revision, container: container)
        if !Task.isCancelled { byMeaning = found }
    }

    func smartBoard(for scope: LibraryScope) -> Pinboard? {
        guard case let .collection(id) = scope,
              let board = collections.first(where: { $0.id == id }), board.isSmart else { return nil }
        return board
    }

    var smartRule: ((UUID) -> Bool)? {
        guard let rules = smartBoard(for: library.filter.scope)?.compiledRuleSet else { return nil }
        let store = store
        return { id in store.item(for: id).map(rules.matches) ?? false }
    }

    func toggleDetail() {
        if library.openClipID != nil { library.openClipID = nil } else if let focusedClip { library.open(focusedClip) }
    }

    func showsSnippetPlaceholderHint(for scope: LibraryScope) -> Bool {
        !dismissedSnippetHint && !library.isSearching && smartBoard(for: scope)?.isSnippetsSmartCollection == true
    }

    var snippetPlaceholderHint: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: "curlybraces").pestoQuiet().accessibilityHidden(true)
            Text("Snippets fill in placeholders like {{date}} or {{name}} when copied.")
                .font(.footnote).pestoQuiet()
            Spacer(minLength: 4)
            Button {
                withAnimation(Motion.animation(.pestoQuick)) { dismissedSnippetHint = true }
            } label: {
                Image(systemName: "xmark")
                    .font(.caption.weight(.semibold))
                    .pestoQuiet()
                    .frame(minWidth: TouchTarget.minimum, minHeight: TouchTarget.minimum)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .padding(.vertical, -8)
            .padding(.trailing, -8)
            .accessibilityLabel("Dismiss hint")
        }
        .padding(.horizontal, CardGridLayout.margin)
    }

    var notSavedBanner: some View {
        let message = appState.storeFailedOutOfSpace
            ? String(
                localized: "Nothing is saved this session: storage is full so the history could not be opened on disk."
            )
            : String(localized: "Nothing is saved this session: the history could not be opened on disk.")
        return Label(message, systemImage: "bolt.slash")
            .font(.footnote).pestoQuiet().padding(.horizontal, CardGridLayout.margin)
    }

    var commandRouterSyncKey: [Int] {
        [
            listing.ids.prefix(LibraryQuickCopy.slots.upperBound).hashValue,
            library.isSelecting ? 1 : 0,
            library.isSearching ? 1 : 0,
            library.openClipID?.hashValue ?? 0,
            focusedClip?.hashValue ?? 0,
            LibraryQuickCopy.hasModalPresentation(library: library, appState: appState) ? 1 : 0,
            appState.isHistoryLocked ? 1 : 0,
            appState.keyRecoveryState != nil ? 1 : 0,
            appState.secretReveal.isContentCovered ? 1 : 0,
            lockedScope?.hashValue ?? 0,
            horizontalSizeClass == .compact ? 1 : 0
        ]
    }

    var listCommandActions: ListCommandActions {
        let quickCopy = copyAtSlotClosure()
        return ListCommandActions(
            newNote: newNoteClosure(),
            search: searchClosure(),
            toggleDetail: toggleDetailClosure(),
            copySelected: library.isSelecting ? copySelectedClosure() : nil,
            copyAtSlot: quickCopy,
            quickCopyCount: quickCopy == nil ? 0 : min(listing.ids.count, LibraryQuickCopy.slots.upperBound),
            openSettings: openSettingsClosure()
        )
    }

    func canRunGridCommand(allowingCompactDetail: Bool = false) -> Bool {
        guard !appState.isHistoryLocked, appState.keyRecoveryState == nil,
              !LibraryQuickCopy.hasModalPresentation(library: library, appState: appState) else { return false }
        if !allowingCompactDetail, library.openClipID != nil, horizontalSizeClass == .compact {
            return false
        }
        return true
    }

    func newNoteClosure() -> (() -> Void)? {
        guard canRunGridCommand() else { return nil }
        return {
            guard !appState.isHistoryLockedNow(), canRunGridCommand() else { return }
            library.isComposing = true
        }
    }

    func searchClosure() -> (() -> Void)? {
        guard canRunGridCommand() else { return nil }
        return {
            guard !appState.isHistoryLockedNow(), canRunGridCommand() else { return }
            library.isSearching = true
        }
    }

    func toggleDetailClosure() -> (() -> Void)? {
        guard canRunGridCommand(allowingCompactDetail: true),
              library.openClipID != nil || focusedClip != nil else { return nil }
        return {
            guard !appState.isHistoryLockedNow(), canRunGridCommand(allowingCompactDetail: true) else { return }
            toggleDetail()
        }
    }

    func openSettingsClosure() -> (() -> Void)? {
        guard canRunGridCommand() else { return nil }
        return {
            guard !appState.isHistoryLockedNow(), canRunGridCommand() else { return }
            library.openSettings()
        }
    }

    func copyAtSlotClosure() -> ((Int) -> Void)? {
        guard !LibraryQuickCopy.isBlocked(library: library, appState: appState, lockedScope: lockedScope) else {
            return nil
        }
        let topNine = Array(listing.ids.prefix(LibraryQuickCopy.slots.upperBound))
        guard !topNine.isEmpty else { return nil }
        let activeCollectionID: UUID? = if case let .collection(id) = library.filter.scope { id } else { nil }
        return { slot in
            guard !LibraryQuickCopy.isBlocked(library: library, appState: appState, lockedScope: lockedScope),
                  let id = LibraryQuickCopy.clipID(forSlot: slot, in: topNine),
                  let item = store.item(for: id) else { return }
            let lock = appState.secretReveal.collectionLock(locked: lockedCollectionsStored)
            guard lock.admits(collectionID: item.collectionID, in: activeCollectionID) else { return }
            Task {
                guard await appState.copyAsync(item) else { return }
                library.didCopy(item.id)
                Announcer.announce(String(localized: "Copied"))
            }
        }
    }

    func copySelectedClosure() -> (() -> Void)? {
        guard !library.isSearching,
              library.openClipID == nil,
              library.textEdit == nil,
              library.snippetEditor == nil else { return nil }
        let listing = listing
        return {
            guard !library.selectedClipIDs.isEmpty else { return }
            let selected = MobileSelectionBar.orderedSelection(
                ids: library.selectedClipIDs, in: store, indexByID: listing.indexByID
            )
            let hasNonTextual = selected.contains { $0.type != .text && $0.type != .code }
            let textual = selected.filter { $0.type == .text || $0.type == .code }
            if hasNonTextual, selected.count >= 2 {
                let notice = String(localized: "Copy All joins text clips only.")
                appState.tell(notice)
                Announcer.announce(notice)
                return
            }
            guard textual.count >= 2 else { return }
            if appState.copyJoined(textual) { library.endSelection() }
        }
    }
}
