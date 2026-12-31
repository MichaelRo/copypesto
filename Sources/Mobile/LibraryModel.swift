// SPDX-License-Identifier: MIT
import Foundation
import Observation
import PestoCore
import SwiftUI

/// What the one library page is showing and what it has open, kept above the compact and regular layouts so a change
/// of width (Split View, rotation) keeps the scope, the search and the open clip.
@MainActor
@Observable
final class LibraryModel {
    var filter = LibraryFilter()
    var query = ""
    var isSearching = false

    var openClipID: UUID? {
        didSet {
            if textEdit?.clipID != openClipID {
                focusedPlaces = []
                finishTextEdit()
            }
        }
    }

    var previewClipID: UUID?
    var pendingOpenAfterPreview: UUID?
    var pendingOpenForTypingAfterPreview = false
    /// The text editor open in the detail, kept here so a change of layout (the phone's sheet, the pad's inspector)
    /// does not lose what was typed. Memory only, never scene storage: it holds a clip's plaintext.
    var textEdit: TextEditSession?
    var textFocusRequest: UUID?
    /// Saves a finished draft (`MobileAppState.connectTextEdits`): leaving the editor keeps what was typed (ADR 0016).
    @ObservationIgnored var saveTextEdit: ((TextEditSession) -> Void)?
    /// The parts of the open clip that count as its text (the card, a question's fields) holding focus now.
    @ObservationIgnored private var focusedPlaces: Set<String> = []
    @ObservationIgnored private var leaving: Task<Void, Never>?
    /// A field losing focus reports before the next one gains it, sometimes a run-loop turn apart.
    static let focusSettling = Duration.milliseconds(150)
    /// Test seam (`LibraryGridScrollTests`): when set, `LibraryGrid` restores scroll to this card when recreated.
    @ObservationIgnored var scrollAnchor: CardIdentity?
    /// Updated on quantized scroll threshold crossings (never observed in `LibraryGrid.body`) so D7 knows whether the
    /// user is scrolled down when returning from a brief app switch.
    @ObservationIgnored var isScrolledDown = false
    /// Recorded ONLY on `.background` (never `.inactive`) for D7's hybrid `< 120s` stay-in-place scroll retention.
    @ObservationIgnored var backgroundedAt: Date?
    static let foregroundResortThreshold: TimeInterval = 120
    /// Bumped when an active-chip tap, long background return (`>= 120s`), or explicit top jump should scroll to top.
    var scrollToTopRequest = 0
    #if DEBUG
    /// `UITestLayout`: the width class a UI test forces, nil for the real one.
    var forcedSizeClass: UserInterfaceSizeClass? = UITestLayout.initialSizeClass
    #endif

    var forcedSizeClassIfDebug: UserInterfaceSizeClass? {
        #if DEBUG
        forcedSizeClass
        #else
        nil
        #endif
    }

    enum SettingsDestination: Hashable, CaseIterable {
        case keyboard
        case sync
        case snippets
        case insights
        case backup
        case learnedRules
        case setupReview
        case keyboardCollections
    }

    var columns: NavigationSplitViewVisibility = .all
    var showsSettings = false
    /// Where Settings is, for both of its layouts, so a change of width keeps the page.
    var settingsPlace = SettingsPlace()
    /// What Settings has open over itself, which a question about an arriving collection waits for.
    var settingsPresentations: Set<UUID> = []
    var showsQuickInsertSetup = false
    var isComposing = false
    var noteSavesToAll = false
    var snippetEditor: SnippetEditorTarget?
    var pendingSnippetAfterComposing: SnippetEditorTarget?
    var picksSyncFolder = false
    var isNamingCollection = false
    /// The clips New Collection… from a menu, or a clip dropped on the + chip, files in the collection it creates.
    var pendingCollectionClipIDs: [UUID] = []
    var isImportingCollection = false
    var editingCollection: Pinboard?
    var renamingClipID: UUID?
    var renameDraft = ""
    var pendingDelete: UUID?
    var draggingClipID: UUID?
    var draggingClipIDs: Set<UUID> = []
    var sharing: ClipShare?
    var flashedClipID: UUID?
    var copyCount = 0
    var isSelecting = false
    var selectedClipIDs: Set<UUID> = []
    var isAsking = false
    private(set) var activeAskSentence: String?
    private(set) var lastAppliedAskKeywords: String?
    private(set) var askGeneration = 0
    @ObservationIgnored private var menuPresentationGeneration = 0
    @ObservationIgnored var visibleResultCount = 0
    var visibleResultIDs: [UUID] = []
    @ObservationIgnored private var askTask: Task<Void, Never>?
    @ObservationIgnored private var cachedAppsRevision = -1
    @ObservationIgnored private var cachedAppsList: [SourceApp] = []
    /// Bumped when the grid should take the history's order again (`GridOrder`).
    private(set) var orderVersion = 0
    @ObservationIgnored let order = GridOrder()

    /// New Snippet's sheet, the one snippet editor of its own (ADR 0016): an existing snippet is edited in its card.
    struct SnippetEditorTarget: Equatable, Identifiable {
        var initialText = ""

        var id: String {
            "new"
        }

        static func new(initialText: String = "") -> Self {
            Self(initialText: initialText)
        }
    }

    struct TextEditSession: Equatable {
        let clipID: UUID
        let revision: String
        let original: String
        var draft: String

        var hasChanges: Bool {
            draft != original
        }
    }

    func clearDrag() {
        draggingClipID = nil
        draggingClipIDs = []
    }

    func open(_ id: UUID) {
        clearDrag()
        previewClipID = nil
        openClipID = id
    }

    /// The card menu's Edit Text…: the detail opens with the cursor in its card (ADR 0016), which takes the request
    /// once its text is loaded.
    func openForTyping(_ id: UUID) {
        open(id)
        textFocusRequest = id
    }

    /// Opens a clip's detail from Quick Look Preview after the preview sheet finishes dismissing.
    func openFromPreview(_ id: UUID, forTyping: Bool = false) {
        pendingOpenAfterPreview = id
        pendingOpenForTypingAfterPreview = forTyping
        previewClipID = nil
    }

    func presentPendingDetailIfNeeded() {
        guard let pending = pendingOpenAfterPreview else { return }
        let focusTyping = pendingOpenForTypingAfterPreview
        pendingOpenAfterPreview = nil
        pendingOpenForTypingAfterPreview = false
        if focusTyping {
            openForTyping(pending)
        } else {
            openClipID = pending
        }
    }

    func preview(_ id: UUID) {
        previewClipID = id
    }

    /// A tap on a picture's card. The iPad's inspector, when it is open, follows to the same clip, so closing the
    /// preview does not leave another clip's details beside the grid.
    func previewFromCard(_ id: UUID) {
        clearDrag()
        if openClipID != nil { openClipID = id }
        previewClipID = id
    }

    func beginRenaming(_ id: UUID, currentTitle: String?) {
        renamingClipID = id
        renameDraft = currentTitle ?? ""
    }

    func cancelRenaming() {
        renamingClipID = nil
        renameDraft = ""
    }

    func beginTextEdit(of id: UUID, text: String, revision: String) {
        textEdit = TextEditSession(clipID: id, revision: revision, original: text, draft: text)
    }

    /// Text typed into the detail's card (ADR 0016). A draft starts only once the text differs, over the revision it
    /// was shown at, and keeps that start while it runs; typing into another clip saves the open draft first.
    func type(_ text: String, in id: UUID, original: String, revision: String) {
        if let edit = textEdit, edit.clipID != id { finishTextEdit() }
        if textEdit == nil {
            guard text != original else { return }
            textEdit = TextEditSession(clipID: id, revision: revision, original: original, draft: text)
        } else {
            textEdit?.draft = text
        }
    }

    /// Leaving the editor (Done, a swipe down, another clip, focus moving away) saves a changed draft; Undo takes it
    /// back.
    func finishTextEdit() {
        guard let edit = textEdit else { return }
        textEdit = nil
        if edit.hasChanges { saveTextEdit?(edit) }
    }

    /// The clip's text and its questions count as one place (ADR 0016): moving between them saves nothing, and the
    /// draft is saved once focus has left them all.
    func editingFocus(_ place: String, _ focused: Bool) {
        leaving?.cancel()
        leaving = nil
        if focused {
            focusedPlaces.insert(place)
            return
        }
        focusedPlaces.remove(place)
        guard focusedPlaces.isEmpty else { return }
        leaving = Task { [weak self] in
            try? await Task.sleep(for: Self.focusSettling)
            guard !Task.isCancelled, let self, focusedPlaces.isEmpty else { return }
            finishTextEdit()
        }
    }

    /// Make Question on a clip that is not a snippet yet writes the draft itself (ADR 0016): the draft ends here so
    /// leaving the text does not save it a second time over the old revision.
    func handOverTextEdit() {
        leaving?.cancel()
        leaving = nil
        textEdit = nil
    }

    func takeTextEdit(of id: UUID) -> TextEditSession? {
        guard let edit = textEdit, edit.clipID == id else { return nil }
        handOverTextEdit()
        return edit
    }

    /// A draft taken for a write that did not happen; one started since wins.
    func putBack(_ edit: TextEditSession?) {
        if textEdit == nil { textEdit = edit }
    }

    func discardTextEditIfStale(for id: UUID, revision: String) {
        guard let edit = textEdit, edit.clipID == id, edit.revision != revision else { return }
        endTextEdit()
    }

    func endTextEdit() {
        textEdit = nil
    }

    /// The text the clip's card shows now: the draft while one is typed, else what the clip holds.
    func shownText(of id: UUID, stored: String) -> String {
        if let edit = textEdit, edit.clipID == id { return edit.draft }
        return stored
    }

    func isEditingText(of id: UUID) -> Bool {
        textEdit?.clipID == id
    }

    func beginNewSnippet(initialText: String = "") {
        snippetEditor = .new(initialText: initialText)
    }

    func switchFromComposeToSnippet(initialText: String = "") {
        pendingSnippetAfterComposing = .new(initialText: initialText)
        isComposing = false
    }

    func presentPendingSnippetIfNeeded() {
        guard let pending = pendingSnippetAfterComposing else { return }
        pendingSnippetAfterComposing = nil
        snippetEditor = pending
    }

    func beginSelection(with initialID: UUID? = nil) {
        isSelecting = true
        if let initialID { selectedClipIDs.insert(initialID) }
    }

    func toggleSelection(_ id: UUID) {
        if selectedClipIDs.contains(id) {
            selectedClipIDs.remove(id)
        } else {
            selectedClipIDs.insert(id)
        }
    }

    /// Deselect All shows only when every clip on screen is selected; a count would match a selection kept from before
    /// a
    /// search that holds other clips.
    var selectsEveryVisibleResult: Bool {
        !visibleResultIDs.isEmpty && Set(visibleResultIDs).isSubset(of: selectedClipIDs)
    }

    func selectAll(_ ids: [UUID]) {
        isSelecting = true
        selectedClipIDs.formUnion(ids)
    }

    func applyDragSelection(
        from anchorID: UUID,
        to currentID: UUID,
        in visibleIDs: [UUID],
        baseSelection: Set<UUID>,
        selecting: Bool
    ) {
        guard let start = visibleIDs.firstIndex(of: anchorID),
              let end = visibleIDs.firstIndex(of: currentID) else { return }
        applyDragSelection(
            fromIndex: start,
            toIndex: end,
            in: visibleIDs,
            baseSelection: baseSelection,
            selecting: selecting
        )
    }

    func applyDragSelection(
        fromIndex start: Int,
        toIndex end: Int,
        in visibleIDs: [UUID],
        baseSelection: Set<UUID>,
        selecting: Bool
    ) {
        guard visibleIDs.indices.contains(start), visibleIDs.indices.contains(end) else { return }
        let range = min(start, end)...max(start, end)
        var updated = baseSelection
        for index in range {
            if selecting {
                updated.insert(visibleIDs[index])
            } else {
                updated.remove(visibleIDs[index])
            }
        }
        if selectedClipIDs != updated {
            selectedClipIDs = updated
        }
    }

    func endSelection() {
        isSelecting = false
        selectedClipIDs = []
        clearDrag()
    }

    var collectionIDForReordering: UUID? {
        guard !isSelecting, !isSearching, !filter.hasAnySearchFilter,
              query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              case let .collection(id) = filter.scope else { return nil }
        return id
    }

    func targetCollectionID(in collections: [Pinboard]) -> UUID? {
        guard case let .collection(id) = filter.scope,
              let board = collections.first(where: { $0.id == id }),
              !board.isSmart else { return nil }
        return id
    }

    func openSettings(at destination: SettingsDestination? = nil) {
        settingsPlace = destination.map(SettingsPlace.init) ?? SettingsPlace()
        showsSettings = true
    }

    /// The history locked: nothing it had open, typed or was about to delete comes back with the unlock.
    func closeEverything() {
        menuPresentationGeneration &+= 1
        query = ""
        isSearching = false
        filter.endSearch()
        handOverTextEdit()
        focusedPlaces = []
        textFocusRequest = nil
        openClipID = nil
        previewClipID = nil
        pendingOpenAfterPreview = nil
        pendingOpenForTypingAfterPreview = false
        textEdit = nil
        snippetEditor = nil
        scrollAnchor = nil
        isScrolledDown = false
        backgroundedAt = nil
        showsSettings = false
        settingsPlace = SettingsPlace()
        isComposing = false
        noteSavesToAll = false
        pendingSnippetAfterComposing = nil
        picksSyncFolder = false
        isNamingCollection = false
        pendingCollectionClipIDs = []
        isImportingCollection = false
        editingCollection = nil
        renamingClipID = nil
        renameDraft = ""
        pendingDelete = nil
        clearDrag()
        sharing = nil
        cancelAsk()
        endSelection()
        resort()
    }

    func didCopy(_ id: UUID) {
        clearDrag()
        copyCount += 1
        flashedClipID = id
        let count = copyCount
        Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(450))
            guard let self, copyCount == count else { return }
            flashedClipID = nil
        }
    }

    /// A clip from the widget: the library goes back to All, out of any search, and takes the history's order (a copy
    /// moved the clip to the front). A copied clip's card flashes; a clip opened from the widget opens in its detail.
    func show(_ id: UUID, opensDetail: Bool) {
        cancelAsk()
        filter = LibraryFilter()
        query = ""
        isSearching = false
        openClipID = nil
        previewClipID = nil
        pendingOpenAfterPreview = nil
        pendingOpenForTypingAfterPreview = false
        resort()
        if opensDetail {
            open(id)
        } else {
            didCopy(id)
        }
    }

    func availableApps(in store: HistoryStore?) -> [SourceApp] {
        guard isSearching, let store else {
            if store == nil {
                cachedAppsRevision = -1
                cachedAppsList = []
            }
            return []
        }
        if store.revision != cachedAppsRevision {
            cachedAppsList = LibraryFilter.availableApps(in: store.items)
            cachedAppsRevision = store.revision
        }
        return cachedAppsList
    }

    func appName(for bundleID: String, in store: HistoryStore?) -> String? {
        if let hit = cachedAppsList.first(where: { $0.bundleID == bundleID }) {
            return hit.name
        }
        guard let items = store?.items else { return nil }
        return items.first { $0.sourceBundleID == bundleID && $0.knownSourceAppName != nil }?.knownSourceAppName
            ?? LibraryFilter.availableApps(in: items).first { $0.bundleID == bundleID }?.name
    }

    func openSearch(_ text: String) {
        cancelAsk()
        filter = LibraryFilter()
        query = text
        isSearching = true
        openClipID = nil
        endSelection()
        resort()
    }

    func resort() {
        order.resort()
        orderVersion += 1
    }

    func endSearch() {
        cancelAsk()
        lastAppliedAskKeywords = nil
        query = ""
        filter.endSearch()
    }
}

extension LibraryModel {
    func resortAndScrollToTop() {
        resort()
        scrollToTopRequest &+= 1
    }

    /// D7: records background entry timestamp (called only on `.background`, never on `.inactive`).
    func noteDidEnterBackground(at now: Date) {
        backgroundedAt = now
    }

    /// D7: hybrid `< 120s` stay-in-place retention when scrolled down; resorts and scrolls to top after `>= 120s`,
    /// or resorts in place when already near the top or on initial launch.
    func handleDidBecomeActive(at now: Date) {
        guard let backgroundedAt else {
            resort()
            return
        }
        self.backgroundedAt = nil
        let elapsed = now.timeIntervalSince(backgroundedAt)
        if elapsed >= Self.foregroundResortThreshold {
            resortAndScrollToTop()
        } else if !isScrolledDown {
            resort()
        }
    }

    var canOfferAsk: Bool {
        AskHeuristic.offersAsk(text: query, lastAppliedKeywords: filter.hasAsk ? lastAppliedAskKeywords : nil)
    }

    func startAsk(
        using runAsk: @escaping @MainActor (String) async -> AskPestoQuery,
        isLocked: @escaping @MainActor () -> Bool
    ) {
        let sentence = query
        guard !sentence.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        cancelAsk()
        askGeneration &+= 1
        let expectedGeneration = askGeneration
        activeAskSentence = sentence
        isAsking = true
        askTask = Task { @MainActor [weak self] in
            let answer = await runAsk(sentence)
            guard let self, !Task.isCancelled, askGeneration == expectedGeneration else { return }
            isAsking = false
            activeAskSentence = nil
            askTask = nil
            withAnimation(Motion.animation(.pestoQuick)) {
                _ = applyAnswer(answer, to: sentence, isLocked: isLocked())
            }
        }
    }

    func cancelAsk() {
        askTask?.cancel()
        askTask = nil
        askGeneration &+= 1
        activeAskSentence = nil
        isAsking = false
    }

    /// Ask Pesto's answer: its words go to the search field and its kinds and range to the filter.
    func apply(_ query: AskPestoQuery) {
        self.query = query.keywords
        lastAppliedAskKeywords = query.keywords.trimmingCharacters(in: .whitespaces)
        isSearching = true
        filter.apply(query)
    }

    /// The answer to `sentence` arrives after the person may have typed on, ended the search or locked the history;
    /// it is applied only to the search it was asked about. Returns whether it was applied.
    @discardableResult
    func applyAnswer(_ query: AskPestoQuery, to sentence: String, isLocked: Bool) -> Bool {
        guard !isLocked, isSearching, self.query == sentence else { return false }
        apply(query)
        return true
    }
}

extension LibraryModel {
    /// Defers sheet/modal state flips one main-actor turn so UIKit's `UIContextMenuInteraction` finishes dismissing
    /// before presenting a sheet (prevents dropped sheets from Menu/contextMenu taps on iOS 26/27).
    func presentAfterMenu(_ change: @escaping @MainActor () -> Void) {
        menuPresentationGeneration &+= 1
        let expected = menuPresentationGeneration
        Task { @MainActor [weak self] in
            await Task.yield()
            guard let self, menuPresentationGeneration == expected else { return }
            change()
        }
    }

    /// New Collection…: the editor opens, and the clips go into the collection it makes.
    func beginNewCollection(with ids: [UUID]) {
        pendingCollectionClipIDs = ids
        isNamingCollection = true
    }
}
