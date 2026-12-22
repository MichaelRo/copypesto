// SPDX-License-Identifier: MIT
import AppKit
import Combine
import PestoCore
import SwiftData
import SwiftUI

// Horizontal scroll grid of `ClipboardCard` views backed by a live SwiftData query.
// Cards share a single `.ultraThinMaterial` rail. Tapping a card writes its payload
// to NSPasteboard and triggers the 3-tier paste strategy.
//
// Multi-select: press Space to toggle selection of the focused card.
// When >1 cards are selected, an action bar offers Paste All (one block) and Paste One by One (a `PasteStack`).

struct GridView: View {
    /// When `true`, tapping or pressing Return copies the item to the clipboard instead of
    /// auto-pasting and closing the overlay. Used by the floating window when the user has
    /// opted out of auto-paste.
    var copyOnly: Bool = false
    /// When `true`, tapping or pressing Return triggers an immediate paste via the
    /// `executePasteItem` path (capture focus → write → CGEvent) without going through
    /// the overlay-hide state machine. Used by the floating window when auto-paste is on.
    /// Mutually exclusive with `copyOnly`; if both are set, `copyOnly` wins.
    var pasteImmediately: Bool = false
    var onFocusChanged: ((Color, CGFloat) -> Void)?

    /// The whole history, from the store the shelf and the floating window share (`HistoryStore`).
    var items: [ClipboardItem] {
        appState.historyStore?.items ?? []
    }

    var pinboards: [Pinboard] {
        appState.historyStore?.pinboards ?? []
    }

    @Environment(AppState.self) var appState: AppState
    @Environment(\.shelfActions) var shelfActions: ShelfActionDispatcher
    @Environment(\.modelContext) var modelContext
    @Environment(\.pestoAccent) var accent
    @State var cardInsertionBar: CollectionReorder.InsertionBar?
    @State var focusedIndex = 0
    @State var focusAnchor = FocusedCardAnchor()
    @State var focusedID: UUID?
    @State var firstIDAtClose: UUID?
    @State var keyboardRevealedID: UUID?
    @State var pointerOrigin: CGPoint?
    @State var scrollState = ShelfScrollState()
    @State var scrollTrigger = ShelfScrollTrigger()
    @State var showRequest: ShowRequest?
    @State var flashedID: UUID?
    @State var selection = GridSelection()
    @State var quickLookController = QuickLookPreviewController()
    @State var contextMenuKeyBridge = ContextMenuKeyBridge()
    @AppStorage(Setting.screenSharingPrivacy) var screenSharingPrivacy: Bool
    @AppStorage(Setting.cardSize) var cardSizeRaw: String
    @AppStorage(Setting.cardWidth) var cardWidth: Int
    @AppStorage(Setting.nsfwMode) var nsfwModeRaw: String
    @AppStorage(Setting.skipSensitiveMedia) var skipSensitiveMedia: Bool
    @AppStorage(Setting.lockedCollections) var lockedCollectionsStored: String
    @State var previousCollectionID: UUID?
    @State var collectionShift: CGFloat = 0
    @State var detail = ShelfDetail()
    @State var switchPolicy = SwitchQualityPolicy()
    @State var settleTask: Task<Void, Never>?
    @State var pendingCycleSteps = 0
    @State var lastCycleApplied = ContinuousClock.now - .seconds(1)
    @State var cycleTask: Task<Void, Never>?
    @State var collectionSwitchTask: Task<Void, Never>?
    @State var collectionOpacity: Double = 1
    /// Number of filtered items currently shown. Extends by 200 when the user reaches the
    /// last visible card, giving infinite-scroll pagination.
    static let initialDisplayLimit = ShelfPagination.initialLimit
    @State var displayLimit = initialDisplayLimit
    @State var semanticSupplement: [ClipboardItem] = []
    /// The clips waiting for the person to confirm deleting them (one, or the whole selection).
    @State var pendingDelete: [UUID]?
    /// Cached result of the filter pipeline. Recomputed via onChange(of: filterKey) so
    /// the O(n × passes) work runs only when filter inputs change, not on every body call
    /// (which fires on every hover, focus change, and @Published update in AppState).
    @State var cachedFilteredItems: [ClipboardItem] = []
    /// The ids of `cachedFilteredItems`, from the index, so no pass over the clips is needed to read them.
    @State var cachedFilteredIDs: [UUID] = []
    /// Visible slice of `cachedFilteredItems` up to `displayLimit`, stored so focus changes do not re-slice the array.
    @State var displayedItems: [ClipboardItem] = []
    @State var displayedIndexByID: [UUID: Int] = [:]
    /// Bumped when a clip is edited in a way the filter reads (sensitive mark, collection, tags), which the other
    /// inputs of `FilterKey` do not show.
    @State var filterEditGeneration = 0
    /// The key the cached result was computed for, so a switch that already filtered (⌘[ and ⌘]) is not filtered again
    /// when the key change reaches `onChange`.
    @State var appliedFilterKey: FilterKey?
    /// Cached from `HistoryStore.pinboards` inside `applyFiltered` so `cardRow` does not read `pinboards` in `body`
    /// while hidden.
    @State var cachedCollections: [CollectionRef] = []
    @State var cachedIsStaticCollectionSelected = false

    // MARK: - Filter inputs key

    /// Cheap Hashable snapshot of every value the filter pipeline reads. Computing this in
    /// body is O(1); the expensive filter runs only when the key actually changes.
    struct FilterKey: Hashable {
        let itemCount: Int
        /// Re-copying or pasting an older clip moves it to the front without changing the count.
        let newestItemID: UUID?
        let newestTimestamp: Date?
        let pinboardCount: Int
        let nsfwEnabled: Bool
        let isSearchActive: Bool
        let showHiddenNSFW: Bool
        let sensitiveOnly: Bool
        let remoteOnly: Bool
        let appChipFilter: Set<String>
        let collectionID: UUID?
        let showPinnedOnly: Bool
        let searchText: String
        let searchTypeFilter: Set<String>
        let searchSourceFilter: Set<String>
        let searchDateFilter: AppState.SearchDateFilter
        let semanticCount: Int
        let editGeneration: Int
        /// A smart collection's rules can be edited without the number of collections changing.
        let collectionRules: Int
        let collectionLock: CollectionLock
        let storeRevision: Int
    }

    var isHostVisible: Bool {
        isPinnedHost ? appState.isPinnedWindowVisible : appState.isOverlayVisible
    }

    var filterKey: FilterKey {
        guard isHostVisible else {
            return appliedFilterKey ?? Self.emptyFilterKey
        }
        return liveFilterKey()
    }

    var cardDimensions: CGSize {
        CardSize.dimensions(sizeRaw: cardSizeRaw, customWidth: cardWidth)
    }

    /// Guards against rapid double-taps triggering two pastes on the same item.
    @State var isPasting = false
    @Environment(\.layoutDirection) var layoutDirection

    /// Hidden (blurred) clips the person has chosen to show (synced with Clip Details).
    var revealedIDs: Set<UUID> {
        appState.revealedCoverIDs
    }

    /// Bumped when a secret the person chose to show must hide again (ADR 0003).
    @State var hideSecretsGeneration = 0

    var isPrivacyBlurred: Bool {
        appState.isContentCovered(screenSharingPrivacy: screenSharingPrivacy)
    }

    /// Visible subset of `cachedFilteredItems` — limited to `displayLimit` for scroll performance.
    var nsfwMode: NSFWMode {
        contentFilter.displayMode
    }

    var contentFilter: NSFWMode.Selection {
        NSFWMode.Selection(displayModeRaw: nsfwModeRaw, strict: skipSensitiveMedia)
    }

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
            isSearching: !appState.searchText.trimmingCharacters(in: .whitespaces).isEmpty,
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

    /// The floating window hosts this grid with `copyOnly` or `pasteImmediately` (Settings → General); the shelf with
    /// neither. Which window's visibility, keys and Escape apply follows the host, not the paste behaviour.
    var isPinnedHost: Bool {
        GridHost(copyOnly: copyOnly, pasteImmediately: pasteImmediately) == .pinnedWindow
    }

    var detailSuppressed: Bool {
        DetailPopoverPolicy.isSuppressed(
            isLocked: appState.isHistoryLocked,
            isShelfVisible: isPinnedHost ? appState.isPinnedWindowVisible : appState.isOverlayVisible,
            voiceOverEnabled: DetailPopoverPolicy.effectiveVoiceOver(
                systemEnabled: NSWorkspace.shared.isVoiceOverEnabled
            )
        )
    }

    var body: some View {
        VStack(spacing: 0) {
            // swiftlint:disable:next redundant_discardable_let
            let _ = RenderProbe.hit("GridView")
            KeyboardNavigationWrapper(
                focusedIndex: $focusedIndex,
                itemCount: displayedItems.count,
                isSearchActive: appState.isSearchActive,
                isOverlayVisible: isPinnedHost ? appState.isPinnedWindowVisible : appState.isOverlayVisible,
                isEditingCollection: appState.isEditingCollection,
                isConfirming: isConfirmingAction,
                isLocked: appState.isHistoryLocked,
                onEscape: handleEscape,
                onDismissShelf: isPinnedHost ? nil : { appState.close() },
                onReturn: handleReturn,
                onSpace: handleSpace,
                onCharacterTyped: { appState.typeIntoSearch($0) },
                onEscapeFromSearch: {
                    appState.isSearchActive = false
                },
                onArrowKey: arrowKeyMoved,
                onPrevPinboard: { cyclePinboard(forward: false) },
                onNextPinboard: { cyclePinboard(forward: true) },
                onPrevAppChip: { cycleAppChip(forward: false) },
                onNextAppChip: { cycleAppChip(forward: true) },
                onDelete: requestDeleteForKey,
                onSelectAll: selectAllShown,
                onReturnFromSearch: handleReturnFromSearch,
                onReturnPlainFromSearch: pastePlainFromSearch,
                cardSpan: cardDimensions.width + 8,
                onOpenSettings: { appState.openSettingsFromOverlay?() },
                onNewCollection: { appState.isCreatingCollection = true },
                onPasteAllSelected: pasteAllSelected,
                onPasteSelectedOneByOne: pasteSelectedOneByOne,
                onUndo: { appState.performUndo() },
                onRedo: { appState.performRedo() },
                searchTextIsEmpty: { appState.searchText.isEmpty },
                onPasteNth: pasteNth,
                onShowActions: {
                    let host = isPinnedHost ? "pinned" : "shelf"
                    let place = "host=\(host) focused=\(focusedIndex) of \(displayedItems.count)"
                    Task { await focusAnchor.showActionsWhenReady(context: place) }
                },
                onCopy: copyFocused,
                onAskFromSearch: { Task { await appState.askPesto() } },
                onShowHidden: showFocusedHidden,
                onShowDetails: showFocusedDetails,
                onConfirm: handleConfirmKey,
                onCancelConfirmation: handleCancelConfirmationKey,
                onSearch: { appState.isSearchActive = true },
                onSaveImage: saveFocusedImage,
                onQuickLook: quickLookFocused,
                onReturnPlain: pastePlainFocused,
                content: {
                    ShelfScrollContainer(trigger: scrollTrigger) {
                        cardStack
                    }
                    .reportsScrollOffset()
                    // The margin belongs to the scroll view, not the row: scrolling a card to the start then keeps
                    // it,
                    // where padding on the row let the first card sit flush against the screen edge.
                    .contentMargins(.horizontal, 16, for: .scrollContent)
                    .offset(x: collectionShift)
                    .opacity(collectionOpacity)
                    .onScrollPhaseChange { _, phase in
                        let scrolling = phase == .interacting || phase == .decelerating
                        if scrollState.isScrolling != scrolling { scrollState.isScrolling = scrolling }
                        // Only user-initiated scrolling clears keyboard/hover dwell state; programmatic
                        // `scrollToFocused(animated: true)` enters `.decelerating` and would re-trigger `GridView`.
                        if phase == .interacting {
                            if keyboardRevealedID != nil { keyboardRevealedID = nil }
                            if pointerOrigin != nil { pointerOrigin = nil }
                            if scrollState.pointerHasMoved { scrollState.pointerHasMoved = false }
                        }
                    }
                    .onContinuousHover(coordinateSpace: .global) { phase in
                        guard case let .active(point) = phase, !scrollState.pointerHasMoved else { return }
                        guard let origin = pointerOrigin else { return pointerOrigin = point }
                        if DetailPopoverPolicy
                            .pointerMoved(from: origin, to: point) { scrollState.pointerHasMoved = true }
                    }
                    .bridgeContextMenuKeys(
                        contextMenuKeyBridge,
                        isVisible: isPinnedHost ? appState.isPinnedWindowVisible : appState.isOverlayVisible
                    ) { scrollState.menuOpened() }
                    .onReceive(Publishers.MergeMany(AnimatedImageSettings.changes
                            .map { NotificationCenter.default.publisher(for: $0) }))
                    { _ in
                        scrollState.refreshAutoPlay()
                    }
                    .accessibilityLabel("Clips")
                        .accessibilityValue(CountText.clips(cachedFilteredItems.count))
                }
            )
            .frame(height: cardDimensions.height + ShelfHeight.liftRoom)
            .contextMenu { backgroundContextMenu }
            .onChange(of: noResultsAdvice, initial: true) { _, advice in
                appState.noResultsAdvice = advice
            }
            .overlay { emptyStateOverlay }
        }
        .padding(.bottom, ShelfHeight.bottomSlot)
        .overlay(alignment: .bottomTrailing) {
            if !copyOnly, selection.count > 1 {
                actionBar
                    .disabled(isConfirmingAction)
                    .padding(.trailing, 16)
                    .padding(.bottom, ShelfHeight.bottomCapsuleInset())
                    .transition(.opacity.combined(with: .offset(y: 8)).combined(with: .scale(
                        scale: 0.96, anchor: .bottomTrailing
                    )))
            }
        }
        .animation(Motion.animation(.pestoMove), value: selection.count > 1)
        .overlay { confirmationOverlay }
        .animation(Motion.animation(.pestoQuick), value: isConfirmingAction)
        // Single consolidated handler — three separate handlers existed before, making it
        // hard to reason about ordering and easy to accidentally add a fourth.
        .onChange(of: appState.uiTestWalkRequest) { _, _ in walkShelfToEnd() }
        .onChange(of: appState.uiTestBench) { _, request in
            if let request { runBench(request) }
        }
        .onChange(of: appState.isOverlayVisible) { _, visible in
            handleOverlayVisibilityChange(visible)
        }
        .onChange(of: appState.undoGeneration) { _, _ in filterEditGeneration += 1 }
        .onChange(of: appState.textEditGeneration) { _, _ in filterEditGeneration += 1 }
        .onChange(of: appState.pendingFocusClipID) { _, _ in focusPendingClip() }
        .onChange(of: appState.searchText) { _, _ in
            displayLimit = Self.initialDisplayLimit
            keyboardRevealedID = nil
        }
        .onChange(of: selection.count) { _, count in SelectionAnnouncement.announce(count: count) }
        .onChange(of: appState.isOverlayVisible) { _, visible in
            if !visible {
                if let openID = appState.openTextEditClipID, appState.revealedCoverIDs.contains(openID) {
                    appState.revealedCoverIDs = [openID]
                } else {
                    appState.revealedCoverIDs = []
                }
                if let openID = appState.openTextEditClipID, appState.revealedSecretIDs.contains(openID) {
                    appState.revealedSecretIDs = [openID]
                } else {
                    appState.revealedSecretIDs = []
                }
                hideSecretsGeneration += 1
                quickLookController.close()
            }
        }
        .onChange(of: appState.isHistoryLocked) { _, locked in
            if locked {
                pendingDelete = nil
                hideSecretsGeneration += 1
                quickLookController.close()
            }
        }
        .onChange(of: isPrivacyBlurred) { _, blurred in
            if blurred {
                pendingDelete = nil
                appState.cancelHardSecretConfirmation(for: confirmationSurface)
            }
        }
        .onChange(of: appState.isSearchActive) { _, _ in
            appState.cancelHardSecretConfirmation(for: confirmationSurface)
        }
        .onChange(of: appState.appChipFilter) { _, _ in
            appState.cancelHardSecretConfirmation(for: confirmationSurface)
        }
        .onChange(of: appState.isCreatingCollection) { _, creating in
            if creating { appState.cancelHardSecretConfirmation(for: confirmationSurface) }
        }
        .onChange(of: appState.shelfHardSecretConfirmation?.id) { _, id in
            if id != nil { pendingDelete = nil }
        }
        .task(id: appState.searchText) { await updateSemanticResults() }
        .onChange(of: appState.selectedCollectionID) { old, new in
            appState.cancelHardSecretConfirmation(for: confirmationSurface)
            displayLimit = Self.initialDisplayLimit
            previousCollectionID = new
            collectionSwitched(from: old, to: new)
        }
        .onChange(of: appState.showPinnedOnly) { _, _ in
            appState.cancelHardSecretConfirmation(for: confirmationSurface)
            displayLimit = Self.initialDisplayLimit
            focusedIndex = 0
        }
        .onChange(of: appState.isPinnedWindowVisible) { _, visible in
            guard isPinnedHost else { return }
            if !visible {
                pendingDelete = nil
                hideSecretsGeneration += 1
                if let openID = appState.openTextEditClipID, appState.revealedSecretIDs.contains(openID) {
                    appState.revealedSecretIDs = [openID]
                } else {
                    appState.revealedSecretIDs = []
                }
                if let openID = appState.openTextEditClipID, appState.revealedCoverIDs.contains(openID) {
                    appState.revealedCoverIDs = [openID]
                } else {
                    appState.revealedCoverIDs = []
                }
            }
            if visible {
                setDisplayLimit(Self.initialDisplayLimit)
                focusedIndex = 0
                scrollToStart()
            }
        }
        .onChange(of: displayedItems.count) { _, count in
            // A clip deleted or filtered out under the focus must not leave it past the end of the shelf.
            if focusedIndex >= count { focusedIndex = max(0, count - 1) }
        }
        .onChange(of: focusedIndex) { _, idx in
            guard idx < displayedItems.count else { return }
            let item = displayedItems[idx]
            focusedID = item.id
            if !isPinnedHost {
                appState.focusedClipChanged(item.id)
            }
            let color = item.sourceDominantColorHex.flatMap { Color(hex: $0) } ?? .clear
            onFocusChanged?(color, CGFloat(idx) / max(1, CGFloat(displayedItems.count - 1)))
            quickLookController.reconcileWithPanel()
            if quickLookController.isOpen {
                if ShelfKeyGate.quickLookAllowed(
                    isHidden: item.sensitivityRaw != nil,
                    isFilteredContent: item.isNSFW,
                    isPendingAnalysis: item.analysisPending,
                    isCoveredForSharing: isPrivacyBlurred
                ) {
                    quickLookController.show(item: item)
                } else {
                    quickLookController.close()
                }
            }
        }
        // Filter cache: compute once on appear, then only when inputs change.
        .onAppear {
            quickLookController.onStateChanged = { isOpen in
                appState.isQuickLookOpen = isOpen
            }
            quickLookController.onClose = {
                appState.onRestoreKeyFocus?()
            }
            syncFilterIfNeeded(isUpdate: false)
        }
        .onChange(of: appState.shelfCatchUpGeneration) { _, _ in
            guard !isPinnedHost else { return }
            syncFilterIfNeeded(isUpdate: false)
        }
        .onChange(of: isHostVisible) { _, visible in
            if !visible {
                collectionSwitchTask?.cancel()
                collectionSwitchTask = nil
                collectionShift = 0
                collectionOpacity = 1
                return
            }
            syncFilterIfNeeded(isUpdate: false)
        }
        .onChange(of: filterKey) { _, key in
            guard isHostVisible, key != appliedFilterKey else { return }
            let scopeChanged = key.collectionID != appliedFilterKey?.collectionID
                || key.showPinnedOnly != appliedFilterKey?.showPinnedOnly
            applyFiltered(computeFiltered(), isUpdate: true)
            appliedFilterKey = key
            if scopeChanged { scrollToStart() }
        }
    }

    private var cardStack: some View {
        cardRow
    }
}

private extension GridView {
    var confirmationSurface: AppState.SecretConfirmationSurface {
        isPinnedHost ? .pinnedWindow : .shelf
    }

    var activeHardSecretConfirmation: AppState.HardSecretConfirmation? {
        guard let confirmation = appState.shelfHardSecretConfirmation,
              confirmation.surface == confirmationSurface else { return nil }
        return confirmation
    }

    var isConfirmingAction: Bool {
        pendingDelete != nil || activeHardSecretConfirmation != nil
    }

    func handleConfirmKey() {
        if pendingDelete != nil {
            confirmDelete()
        } else if activeHardSecretConfirmation != nil {
            appState.finishHardSecretConfirmation(confirmed: true)
        }
    }

    func handleCancelConfirmationKey() {
        if pendingDelete != nil {
            pendingDelete = nil
        } else if activeHardSecretConfirmation != nil {
            appState.cancelHardSecretConfirmation(for: confirmationSurface)
        }
    }

    @ViewBuilder
    var emptyStateOverlay: some View {
        if let emptyState {
            ShelfEmptyStateView(
                state: emptyState,
                query: appState.searchText.trimmingCharacters(in: .whitespaces),
                advice: noResultsAdvice,
                hasKeyboardCursor: appState.isKeyboardOnNoResultsAdvice,
                onAction: { action in
                    switch action {
                    case .openPrivacySettings: PasteboardAccessSettings.open()
                    case .resumeCapturing: appState.resumeCapturing?()
                    case .unlockCollection:
                        if let id = appState.selectedCollectionID {
                            Task { _ = await appState.openLockedCollection(id) }
                        }
                    }
                },
                onAdvice: apply,
                asksFirst: offersAskOnNoResults && AskHeuristic.looksLikeQuestion(appState.searchText),
                onAsk: offersAskOnNoResults ? { Task { await appState.askPesto() } } : nil
            )
        }
    }

    @ViewBuilder
    var confirmationOverlay: some View {
        if let ids = pendingDelete {
            ZStack {
                Color.clear.contentShape(Rectangle()).onTapGesture { pendingDelete = nil }
                ShelfDeleteConfirmation(
                    count: ids.count, undoableCount: undoableDeletionCount(ids), onConfirm: confirmDelete
                ) { pendingDelete = nil }
            }
            .transition(.opacity.combined(with: .scale(scale: 0.96)))
        } else if let confirmation = activeHardSecretConfirmation {
            ZStack {
                Color.clear.contentShape(Rectangle()).onTapGesture {
                    appState.cancelHardSecretConfirmation(for: confirmation.surface)
                }
                ShelfSecretConfirmation(
                    surface: confirmation.surface,
                    onConfirm: { appState.finishHardSecretConfirmation(confirmed: true) },
                    onCancel: { appState.cancelHardSecretConfirmation(for: confirmation.surface) }
                )
            }
            .transition(.opacity.combined(with: .scale(scale: 0.96)))
        }
    }
}
