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

    @Environment(MobileAppState.self) var appState
    @Environment(LibraryModel.self) var library
    @Environment(LibraryCommandRouter.self) private var commandRouter: LibraryCommandRouter?
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.horizontalSizeClass) var horizontalSizeClass
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.pestoAccent) private var accent
    @Environment(\.pestoAccentLabel) private var accentLabel
    @Environment(\.pestoSurface) private var ground
    @Environment(\.pestoCardFill) private var cardFill
    @Environment(\.differentiateWithoutColorOverride) private var differentiateWithoutColorOverride
    @Environment(\.reduceTransparencyOverride) private var reduceTransparencyOverride
    @Query(sort: \Pinboard.sortOrder) private var collections: [Pinboard]
    @State private var commandOwner = UUID()
    @State var focusedClip: UUID?
    /// The minute the cards' ages are read at. A `TimelineView` around the grid kept the grid from drawing any change
    /// until its next tick (an edited card kept its old text), so one task moves this instead.
    @State private var minute = Date.now
    @State private var byMeaning: [UUID] = []
    @State var listing = LibraryListing.Result(ids: [], animates: false)
    @State private var listingVersion: UInt64 = 0
    @State private var hasListed = false
    @State private var handledSyncRevision = 0
    @State private var suppressNextMoveAnimation = false
    @State private var debouncedQuery = ""
    @State private var listedScope: LibraryScope?
    @State private var wasSearching = false
    @State private var wasEmpty = false
    @State private var scrollToTopToken = 0
    @State private var selectionBarHeight: CGFloat = 0
    @State private var ranking = SemanticRanking()
    @State private var reorderDrop = ReorderDropState()
    @AppStorage(Setting.nsfwMode) private var nsfwModeRaw: String
    @AppStorage(Setting.skipSensitiveMedia) private var skipSensitiveMedia: Bool
    @AppStorage(Setting.lockedCollections) var lockedCollectionsStored: String
    @AppStorage(Setting.dismissedSnippetHint) private var dismissedSnippetHint: Bool
    @AppStorage(Setting.appTheme) private var themeRaw: String
    @AppStorage(Setting.appThemeDark) private var darkThemeRaw: String
    @AppStorage(Setting.linkPreviews) private var linkPreviews: Bool
    @AppStorage(Setting.cardTapAction) private var cardTapActionRaw: String

    var body: some View {
        let ids = listing.ids
        let showsChips = showsChipRow && (!store.items.isEmpty || !collections.isEmpty || library.isSearching)
        let displayedScope = listedScope ?? library.filter.scope
        VStack(spacing: 0) {
            if showsChips {
                LibraryChipRow(showsScopes: showsScopeChips)
                    .padding(.vertical, 6)
                    .background(ground)
                    .contentShape(.rect)
            }
            if !appState.storeIsOnDisk {
                notSavedBanner
                    .padding(.top, 8)
            }
            if showsSnippetPlaceholderHint(for: displayedScope), !ids.isEmpty {
                snippetPlaceholderHint
                    .padding(.top, 8)
            }
            LibraryCollectionView(config: collectionConfig(ids: ids, displayedScope: displayedScope))
                .ignoresSafeArea(.container, edges: .bottom)
                .overlay {
                    if let locked = lockedScope(for: displayedScope) {
                        LockedCollectionView(collectionID: locked)
                    } else if appState.isBootstrapping, store.items.isEmpty,
                              !appState.showsWelcome, !appState.willPresentWelcomeOnFirstLaunch()
                    {
                        ProgressView()
                    } else {
                        LibraryEmptyState(
                            isEmpty: hasListed && ids.isEmpty,
                            hasClips: !store.items.isEmpty,
                            scope: displayedScope
                        )
                    }
                    #if DEBUG || PESTO_TEST_HOOKS
                    if RuntimeConfiguration.current.mode == .uiTest, !appState.isBootstrapping, hasListed,
                       !ids.isEmpty
                    {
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
                    .onGeometryChange(for: CGFloat.self, of: \.size.height) { selectionBarHeight = $0 }
            }
        }
        .background(ground.ignoresSafeArea())
        .background { CopyFeedbackBridge() }
        .background { ReorderDropState.FeedbackBridge(state: reorderDrop) }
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
        .onChange(of: listedScope) { oldScope, newScope in
            guard oldScope != nil, oldScope != newScope else { return }
            library.clearDrag()
            reorderDrop.clear()
        }
        .onChange(of: reorderableCollectionID) { _, id in
            if id == nil { reorderDrop.clear() }
        }
        .onChange(of: appState.isHistoryLocked) { _, locked in
            if locked { reorderDrop.clear() }
        }
        .onChange(of: appState.secretReveal.isContentCovered) { _, covered in
            if covered { reorderDrop.clear() }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase != .active {
                library.clearDrag()
                reorderDrop.clear()
            }
        }
        .onKeyPress(.escape) {
            guard library.isSearching,
                  library.openClipID == nil,
                  !LibraryQuickCopy.hasModalPresentation(library: library, appState: appState) else { return .ignored }
            library.isSearching = false
            return .handled
        }
        .focusedSceneValue(\.listCommands, listCommandActions)
        .focusedSceneValue(\.clipCommands, focusedClipCommands)
        .onAppear { commandRouter?.register(listCommandActions, owner: commandOwner) }
        .onChange(of: commandRouterSyncKey) { _, _ in
            commandRouter?.register(listCommandActions, owner: commandOwner)
        }
        .onDisappear {
            library.clearDrag()
            reorderDrop.clear()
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

    private func collectionConfig(
        ids: [UUID],
        displayedScope: LibraryScope
    )
    -> LibraryCollectionView.Configuration {
        LibraryCollectionView.Configuration(
            ids: ids,
            indexByID: listing.indexByID,
            listingVersion: listingVersion,
            animatesChange: listing.animates,
            suppressNextMoveAnimation: suppressNextMoveAnimation,
            displayedScope: displayedScope,
            reorderableCollectionID: reorderableCollectionID,
            badgesByID: visibleCollectionBadgesByID(for: displayedScope),
            nsfwMode: NSFWMode(rawValue: nsfwModeRaw) ?? .blur,
            appearance: ClipCard.Appearance(
                themeRaw: themeRaw, darkThemeRaw: darkThemeRaw, linkPreviews: linkPreviews,
                tapAction: CardTapAction(stored: cardTapActionRaw)
            ),
            minute: minute,
            collections: collections,
            focusedClip: focusedClip,
            scrollToTopToken: scrollToTopToken,
            scrollToTopRequest: library.scrollToTopRequest,
            bottomBarHeight: library.isSelecting ? selectionBarHeight : 0,
            typeSize: typeSize,
            layoutDirection: layoutDirection,
            scenePhase: scenePhase,
            environment: .init(
                accent: accent,
                accentLabel: accentLabel,
                surface: ground,
                cardFill: cardFill,
                differentiateWithoutColorOverride: differentiateWithoutColorOverride,
                reduceTransparencyOverride: reduceTransparencyOverride,
                typeSize: typeSize,
                horizontalSizeClass: horizontalSizeClass
            ),
            store: store,
            appState: appState,
            library: library,
            reorderDrop: reorderDrop,
            onRefresh: {
                await SyncExchange.onPull(appState.sync)
                library.resort()
            },
            onFocusChange: { id in
                focusedClip = id
            },
            onCopyFocused: { id in
                copyFocusedClip(id)
            },
            onOpenFocused: { id in
                guard admittedFocusedItem(id, checkLockNow: true) != nil else { return }
                library.open(id)
            }
        )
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

    var lockedScope: UUID? {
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
        let activeSmartRuleSet = smartBoard(for: key.filter.scope)?.compiledRuleSet
        listing = HangDiagnostics.measure("libraryRelist") {
            LibraryListing.list(
                key, in: store, order: library.order,
                smartRuleSet: activeSmartRuleSet, smartRule: smartRule
            )
        }
        listingVersion &+= 1
        library.visibleResultCount = listing.ids.count
        library.visibleResultIDs = listing.ids
        hasListed = true
        pruneSelection(for: key)
        let scopeChanged = listedScope.map { $0 != key.filter.scope } ?? false
        if scopeChanged || (focusedClip.map { listing.indexByID[$0] == nil } ?? false) {
            focusedClip = nil
        }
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
    func copyFocusedClip(_ id: UUID) {
        guard let item = admittedFocusedItem(id, checkLockNow: true) else { return }
        if library.isSelecting {
            library.toggleSelection(id)
        } else {
            Task {
                guard await appState.copyAsync(item) else { return }
                library.didCopy(item.id)
                Announcer.announce(String(localized: "Copied"))
            }
        }
    }

    func pruneSelection(for key: LibraryListing.Key) {
        guard !library.selectedClipIDs.isEmpty else { return }
        let activeCollectionID: UUID? = if case let .collection(id) = key.filter.scope { id } else { nil }
        let kept = library.selectedClipIDs.filter { id in
            guard let item = store.item(for: id), !item.isDeleted else { return false }
            guard !(key.hidesSensitive && item.isNSFW), appState.canUseBeforeExpiry(item) else { return false }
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
}
