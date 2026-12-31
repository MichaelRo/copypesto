// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

extension GridView {
    private var selectedAppFilterName: String? {
        guard !appState.appChipFilter.isEmpty else { return nil }
        if appState.appChipFilter.count == 1, let bundleID = appState.appChipFilter.first {
            return SourceIconCache.shared.displayName(forBundleID: bundleID) ?? bundleID
        }
        return String(localized: "selected apps")
    }

    var emptyState: ShelfEmptyState? {
        ShelfEmptyState.evaluate(.init(
            hasStorage: appState.historyContainer != nil,
            visibleCount: displayedItems.count,
            isSearching: !effectiveSearchText.trimmingCharacters(in: .whitespaces).isEmpty,
            inCollection: appState.selectedCollectionID != nil || appState.showPinnedOnly,
            selectedAppName: selectedAppFilterName,
            isPaused: appState.isCapturingPaused,
            captureBlocked: PasteboardCaptureAccess.current() == .blocked,
            collectionIsLocked: appState.selectedCollectionID.map {
                LockedCollections.ids(from: lockedCollectionsStored).contains($0)
                    && !appState.openedLockedCollections.contains($0)
            } ?? false
        ))
    }

    var hostKind: GridHost {
        GridHost(copyOnly: copyOnly, pasteImmediately: pasteImmediately)
    }

    /// The floating window hosts this grid with `copyOnly` or `pasteImmediately` (Settings → General); the shelf with
    /// neither. Which window's visibility, keys and Escape apply follows the host, not the paste behaviour.
    var isPinnedHost: Bool {
        hostKind == .pinnedWindow
    }

    var isSearchActiveHere: Bool {
        appState.isSearchActive(for: hostKind)
    }

    /// Search text applicable to this window: ignores live search queries while the other host owns search (M6),
    /// while preserving resting `@tag` chips when neither window is in search mode.
    var effectiveSearchText: String {
        (appState.isSearchActive && appState.searchHost != hostKind) ? "" : appState.searchText
    }

    var detailSuppressed: Bool {
        appState.isQuickLookOpen || DetailPopoverPolicy.isSuppressed(
            isLocked: appState.isHistoryLocked,
            isShelfVisible: isPinnedHost ? appState.isPinnedWindowVisible : appState.isOverlayVisible,
            voiceOverEnabled: DetailPopoverPolicy.effectiveVoiceOver(
                systemEnabled: NSWorkspace.shared.isVoiceOverEnabled
            )
        )
    }

    var cachedFilteredItems: [ClipboardItem] {
        get { contents.filteredItems }
        nonmutating set { contents.filteredItems = newValue }
    }

    var cachedFilteredIDs: [UUID] {
        get { contents.filteredIDs }
        nonmutating set { contents.filteredIDs = newValue }
    }

    var selection: GridSelection {
        get { contents.selection }
        nonmutating set { contents.selection = newValue }
    }

    struct Filtered {
        var items: [ClipboardItem] = []
        var ids: [UUID] = []
    }

    /// ⌥⌘[ and ⌥⌘]: moves the app filter along the chips the bar shows (`AppChipCycle`).
    func cycleAppChip(forward: Bool) {
        let chips = appState.appChipLists[isPinnedHost ? .pinnedWindow : .shelf]
        let next = AppChipCycle.next(current: appState.appChipFilter, chips: chips.map(\.bundleID), forward: forward)
        guard next != appState.appChipFilter else { return }
        appState.appChipFilter = next
        let name = chips.first { next.contains($0.bundleID) }?.name
        Announcer.announce(name.map { String(localized: "Showing clips from \($0)") } ?? String(localized: "All apps"))
    }

    static let emptyFilterKey = FilterKey(
        itemCount: 0, newestItemID: nil, newestTimestamp: nil, pinboardCount: 0,
        nsfwEnabled: false, isSearchActive: false, showHiddenNSFW: false,
        sensitiveOnly: false, remoteOnly: false, appChipFilter: [],
        collectionID: nil, showPinnedOnly: false, searchText: "",
        searchTypeFilter: [], searchSourceFilter: [], searchDateFilter: .all,
        semanticCount: 0, editGeneration: 0, collectionRules: 0,
        collectionLock: CollectionLock(locked: [], opened: []), storeRevision: 0
    )

    func liveFilterKey() -> FilterKey {
        FilterKey(
            itemCount: items.count,
            newestItemID: items.first?.id,
            newestTimestamp: items.first?.timestamp,
            pinboardCount: pinboards.count,
            nsfwEnabled: hidesSensitiveClips,
            isSearchActive: isSearchActiveHere,
            showHiddenNSFW: appState.showHiddenNSFW,
            sensitiveOnly: isSearchActiveHere && appState.searchSensitiveOnly,
            remoteOnly: isSearchActiveHere && appState.searchRemoteOnly,
            appChipFilter: appState.appChipFilter,
            collectionID: appState.selectedCollectionID,
            showPinnedOnly: appState.showPinnedOnly,
            searchText: effectiveSearchText,
            searchTypeFilter: isSearchActiveHere ? appState.searchTypeFilter : [],
            searchSourceFilter: isSearchActiveHere ? appState.searchSourceFilter : [],
            searchDateFilter: isSearchActiveHere ? appState.searchDateFilter : .all,
            semanticCount: isSearchActiveHere ? semanticSupplement.count : 0,
            editGeneration: filterEditGeneration,
            collectionRules: pinboards.reduce(0) { acc, board in
                var hasher = Hasher()
                hasher.combine(board.id)
                hasher.combine(board.name)
                hasher.combine(board.symbolName)
                hasher.combine(board.colorHex)
                hasher.combine(board.smartPredicateData)
                return acc &+ hasher.finalize()
            },
            collectionLock: CollectionLock(
                locked: LockedCollections.ids(from: lockedCollectionsStored), opened: appState.openedLockedCollections
            ),
            storeRevision: isSearchActiveHere
                ? (appState.historyStore?.revision ?? 0)
                : (appState.historyStore?.structuralRevision ?? 0)
        )
    }

    func handleHistoryLockChange(_ locked: Bool) {
        if locked {
            pendingDelete = nil
            selection.clear()
            hideSecretsGeneration += 1
            quickLookController.close()
            displayLimit = Self.initialDisplayLimit
            displayedItems = []
            displayedItemsVersion &+= 1
            displayedIndexByID = [:]
            cachedFilteredItems = []
            cachedFilteredIDs = []
            appliedFilterKey = nil
        } else {
            appliedFilterKey = nil
            syncFilterIfNeeded(isUpdate: false)
        }
    }

    /// End: the oldest clip of the list, laid out or not.
    func focusLastClip() {
        ActivityGate.shared.noteActivity()
        guard let id = cachedFilteredIDs.last else { return }
        if focusedID == id, displayedItems.last?.id == id {
            scrollTrigger.request = ShelfScrollRequest(id: id, animated: false)
            return
        }
        focusClip(id, at: cachedFilteredIDs.count - 1)
        keyboardRevealedID = id
    }

    func syncFilterIfNeeded(isUpdate: Bool) {
        guard !appState.isHistoryLocked else { return }
        let key = liveFilterKey()
        guard key != appliedFilterKey else { return }
        applyFiltered(computeFiltered(), isUpdate: isUpdate)
        appliedFilterKey = key
    }

    /// Runs the filter and returns the result. Called from `onChange(of: filterKey)`, so the work is decoupled from
    /// body,
    /// which fires on every hover and focus event. The typed text, the scope and the chips are decided on the history
    /// index (plain values); only the clips that pass are looked up, and a clip found by meaning is added after the
    /// same scope and chips.
    func computeFiltered() -> Filtered {
        guard !appState.isHistoryLocked, let store = appState.historyStore, let index = store.searchIndex() else {
            return Filtered()
        }
        let query = effectiveSearchText.trimmingCharacters(in: .whitespaces)
        let filter = shelfFilter
        let selectedRuleSet = selectedSmartRuleSet
        var smart: ((UUID) -> Bool)?
        var plainCollection: UUID?
        if let ruleSet = selectedRuleSet {
            smart = { id in store.item(for: id).map { ruleSet.matches($0) } ?? false }
        } else {
            plainCollection = appState.selectedCollectionID.flatMap { id in
                pinboards.contains { $0.id == id } ? id : nil
            }
        }
        let now = Date.now
        let lock = CollectionLock(
            locked: LockedCollections.ids(from: lockedCollectionsStored), opened: appState.openedLockedCollections
        )
        let lockScope = selectedRuleSet == nil ? plainCollection : nil
        var ids = index.matching(
            HistoryCriteria(
                hidesSensitive: filter.hidesSensitive, appBundleIDs: filter.appBundleIDs,
                collectionID: plainCollection, searchActive: filter.searchActive, types: filter.types,
                sources: filter.sources, dateCutoff: filter.dateCutoff, dateBefore: filter.dateBefore,
                sensitiveOnly: filter.sensitiveOnly, remoteOnly: filter.remoteOnly,
                pinnedOnly: appState.showPinnedOnly, query: query,
                now: now, collectionLock: lock
            ),
            smartRuleSet: selectedRuleSet,
            fallback: smart
        )
        var result = ids.compactMap(store.item(for:))
        if !query.isEmpty, !query.hasPrefix("@"), !semanticSupplement.isEmpty {
            let present = Set(ids)
            var addedAny = false
            for item in filter.apply(to: semanticSupplement) where !present.contains(item.id)
                && lock.admits(collectionID: item.collectionID, in: lockScope)
            {
                if !item.isPinned, let expiry = item.expiresAt, expiry != .distantPast, expiry <= now {
                    continue
                }
                result.append(item)
                ids.append(item.id)
                addedAny = true
            }
            if addedAny, plainCollection != nil {
                result = CollectionOrder.sorted(result)
                ids = result.map(\.id)
            }
        }
        return Filtered(items: result, ids: ids)
    }

    /// Puts a new result on the shelf, animating when the change is one that animates. The focus ring stays on a clip
    /// that is still there; the selection keeps what a search or a filter hides, and drops what is gone or locked.
    func applyFiltered(_ filtered: Filtered, isUpdate: Bool) {
        defer { focusPendingClip() }
        cachedCollections = pinboards.map {
            CollectionRef(id: $0.id, name: $0.name, symbolName: $0.symbolName, isSmart: $0.isSmart)
        }
        let isUnfilteredCollectionView = !isSearchActiveHere
            && effectiveSearchText.isEmpty
            && appState.appChipFilter.isEmpty
            && !appState.showPinnedOnly
            && !appState.isHistoryLocked
        cachedIsStaticCollectionSelected = isUnfilteredCollectionView && (appState.selectedCollectionID.flatMap { pid in
            pinboards.first { $0.id == pid }?.isSmart == false
        } ?? false)
        let sliced = Array(filtered.items.prefix(displayLimit))
        let indexByID = Dictionary(
            sliced.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { first, _ in first }
        )
        let shouldAnimate = isUpdate && !filtered.ids.isEmpty
            && ShelfMotion.shouldAnimateChange(from: cachedFilteredIDs, to: filtered.ids)
        shouldAnimateNextRailDiff = shouldAnimate
        cachedFilteredItems = filtered.items
        cachedFilteredIDs = filtered.ids
        displayedItems = sliced
        displayedItemsVersion &+= 1
        displayedIndexByID = indexByID
        selection.prune(where: isStillOffered)
        if let ids = pendingDelete, !ids.allSatisfy(isStillOffered) { pendingDelete = nil }
        guard isUpdate else { return }
        focusedIndex = ShelfFocus.resolvedIndex(focusedID: focusedID, previousIndex: focusedIndex, in: filtered.ids)
        // The ring's clip, whether or not the index moved: a filter can change the clip under the same index.
        focusedID = filtered.ids.indices.contains(focusedIndex) ? filtered.ids[focusedIndex] : nil
    }

    /// Whether a selected clip may still be acted on: not deleted, not expired and admitted by the active collection
    /// lock scope (so leaving an opened locked collection never carries its clips into All or another collection).
    private func isStillOffered(_ id: UUID) -> Bool {
        guard let item = appState.historyStore?.item(for: id) else { return false }
        let hasExpired = item.timedExpiry.map { $0 <= .now } ?? false
        guard !hasExpired else { return false }
        guard !(hidesSensitiveClips && item.isNSFW) else { return false }
        let lockScope: UUID? = smartCollectionRule == nil ? appState.selectedCollectionID : nil
        return appState.collectionLock.admits(collectionID: item.collectionID, in: lockScope)
    }

    /// When sensitive clips are hidden they stay hidden, except in search mode where the person can opt in to seeing
    /// them with the Hidden chip (a per-session toggle on `AppState.showHiddenNSFW`) or Sensitive-only.
    var hidesSensitiveClips: Bool {
        let allowHidden = isSearchActiveHere && (appState.showHiddenNSFW || appState.searchSensitiveOnly)
        return contentFilter.hidesSensitive(allowHidden: allowHidden)
    }

    var shelfFilter: ShelfFilter {
        ShelfFilter(
            hidesSensitive: hidesSensitiveClips,
            appBundleIDs: appState.appChipFilter,
            inCollection: collectionPredicate,
            searchActive: isSearchActiveHere,
            types: isSearchActiveHere ? appState.searchTypeFilter : [],
            sources: isSearchActiveHere ? appState.searchSourceFilter : [],
            date: isSearchActiveHere ? appState.searchDateFilter : .all,
            sensitiveOnly: isSearchActiveHere && appState.searchSensitiveOnly,
            remoteOnly: isSearchActiveHere && appState.searchRemoteOnly
        )
    }

    private var selectedSmartRuleSet: PredicateRuleSet? {
        guard let pid = appState.selectedCollectionID,
              let pinboard = pinboards.first(where: { $0.id == pid }) else { return nil }
        return pinboard.compiledRuleSet
    }

    /// The selected smart collection's rule, or nil for a plain collection or none.
    private var smartCollectionRule: ((ClipboardItem) -> Bool)? {
        guard let ruleSet = selectedSmartRuleSet else { return nil }
        return { ruleSet.matches($0) }
    }

    /// The same rule for a clip that came from the semantic search, which is filtered as clips, not as rows.
    private var collectionPredicate: ((ClipboardItem) -> Bool)? {
        guard let pid = appState.selectedCollectionID, pinboards.contains(where: { $0.id == pid }) else { return nil }
        return smartCollectionRule ?? { $0.collectionID == pid }
    }

    // MARK: - Semantic search

    @MainActor
    func updateSemanticResults() async {
        let query = effectiveSearchText.trimmingCharacters(in: .whitespaces)
        guard SemanticSearch.asksForMeaning(query) else {
            semanticSupplement = []
            return
        }
        // Waits out fast typing: this task restarts on every keystroke and an earlier one is cancelled here.
        try? await Task.sleep(for: SemanticSearch.typingPause)
        guard !Task.isCancelled else { return }
        guard let queryEmbedding = await SemanticIndexer.shared.embed(text: query), !Task.isCancelled else {
            if !Task.isCancelled { semanticSupplement = [] }
            return
        }
        if let container = appState.historyContainer {
            let rankedIDs = await StorageWork.rankSemantic(queryEmbedding: queryEmbedding, in: container)
            guard !Task.isCancelled else { return }
            if let store = appState.historyStore {
                semanticSupplement = rankedIDs.compactMap(store.item(for:))
            } else {
                let byID = Dictionary(items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
                semanticSupplement = rankedIDs.compactMap { byID[$0] }
            }
        } else {
            let snapshot = items
            let byID = Dictionary(snapshot.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            semanticSupplement = SemanticSearch
                .rank(queryEmbedding: queryEmbedding, candidates: snapshot.map { ($0.id, $0.embeddingData) })
                .compactMap { byID[$0] }
        }
    }

    func showActionsForFocused() {
        let host = isPinnedHost ? "pinned" : "shelf"
        let place = "host=\(host) focused=\(focusedIndex) of \(displayedItems.count)"
        guard displayedItems.indices.contains(focusedIndex) else { return }
        let focusedID = displayedItems[focusedIndex].id
        if !focusAnchor.isCardOnScreen(at: focusedIndex) { scrollToFocused(animated: false) }
        Task {
            await focusAnchor.showActionsWhenReady(for: focusedID, atIndex: focusedIndex, context: place)
        }
    }

    func canOfferBackgroundMenuNow() -> Bool {
        !appState.isHistoryLockedNow()
            && !isConfirmingAction
            && appState.shelfAuthentication == nil
            && appState.historyContainer != nil
    }

    func buildBackgroundContextMenu() -> NSMenu? {
        guard canOfferBackgroundMenuNow() else { return nil }
        let session = CardMenuSession()
        let menu = NSMenu()
        menu.allowsContextMenuPlugIns = false
        session.attach(to: menu)
        let board = pinboards.first { $0.id == appState.selectedCollectionID }
        if let board, board.isSnippetsSmartCollection {
            menu.addItem(session.item(title: String(localized: "New Snippet\u{2026}")) {
                guard canOfferBackgroundMenuNow() else { return }
                appState.openNewSnippet?()
            })
        } else {
            let targetID = board.flatMap { $0.isSmart ? nil : $0.id }
            menu.addItem(session.item(title: String(localized: "New Clip\u{2026}")) {
                guard canOfferBackgroundMenuNow() else { return }
                appState.openNewClip?(targetID)
            })
            menu.addItem(session.item(title: String(localized: "New Snippet\u{2026}")) {
                guard canOfferBackgroundMenuNow() else { return }
                appState.openNewSnippet?()
            })
        }
        return menu
    }
}
