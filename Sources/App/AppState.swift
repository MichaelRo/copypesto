// SPDX-License-Identifier: MIT
import AppKit
import Observation
import os
import PestoCore
import SwiftData
import SwiftUI

/// Central observable state object threaded through the view hierarchy.
@MainActor
@Observable
final class AppState {
    var isOverlayVisible = false {
        didSet {
            historyStore?.setVisible((isOverlayVisible || isPinnedWindowVisible) && !isHistoryLocked)
            if !isOverlayVisible {
                if oldValue { shelfClosedAt = .now }
                if !isPinnedWindowVisible { appChipFilter = [] }
                cancelHardSecretConfirmation(for: .shelf)
                // A pointer that was on a banner when the shelf closed never reports leaving it.
                dismissUndoOffer()
                releaseUserError()
                onOverlayHidden?()
                onShelfClosedForShare?()
            }
        }
    }

    /// The history both surfaces read. Set once storage is up.
    @ObservationIgnored var historyStore: HistoryStore?

    /// Called whenever the shelf is set to hidden. Wired by AppDelegate; `takePendingExit()` says why it
    /// closed (`ShelfExit`): a chosen clip is pasted, a dismissal pastes nothing.
    @ObservationIgnored var onOverlayHidden: (() -> Void)?

    /// Called when a copy has been stored, the moment its sound plays. Wired by AppDelegate for the menu bar's lid
    /// lift.
    @ObservationIgnored var onClipStored: (() -> Void)?

    func clipWasStored() {
        onClipStored?()
    }

    /// Restores key focus to the shelf panel (e.g. after Quick Look closes).
    @ObservationIgnored var onRestoreKeyFocus: (() -> Void)?
    private(set) var lastUserError: String?
    @ObservationIgnored private var userErrorDismissal: Task<Void, Never>?
    /// The banner that offers to take back what was just deleted. Set by `offerUndo()`, gone after a while.
    var undoOffer: UndoLabel?
    @ObservationIgnored var undoOfferDismissal: Task<Void, Never>?
    /// The quiet line under the cards that says a double-click pastes (`ClickHintPolicy`).
    var isClickHintVisible = false
    var isSelectionBarVisible = false
    /// The next step the empty search offers (`NoResultsAdvice`); set by the grid while No results shows.
    var noResultsAdvice: NoResultsAdvice?
    @ObservationIgnored var clickHintTask: Task<Void, Never>?
    /// Counts the undos and redos that were applied, so the shelf filters again (a clip moved in or out of a
    /// collection).
    var undoGeneration = 0
    var textEditGeneration = 0
    var shelfCatchUpGeneration = 0
    /// `true` while the pinned floating window is on screen.
    var isPinnedWindowVisible = false {
        didSet {
            historyStore?.setVisible((isOverlayVisible || isPinnedWindowVisible) && !isHistoryLocked)
            if !isPinnedWindowVisible { pinnedWindowDidHide() }
        }
    }

    /// `true` while the system Quick Look panel is open over the shelf.
    var isQuickLookOpen = false
    var isTextEditorOpen = false
    var isAIResultOpen = false

    /// `true` when biometric lock is active — grid is blurred until Touch ID succeeds.
    var isHistoryLocked = false
    /// Prevents automatic biometric re-prompting immediately after a manual lock while the shelf stays visible.
    var suppressAutomaticUnlockPrompt = false
    /// Whether this Mac can ask for Touch ID or a password. Refreshed at launch, every 15 s by the lock watchdog and
    /// when Settings opens, so a view never calls LocalAuthentication itself.
    private(set) var authenticationAvailability = AuthenticationAvailability.available
    @ObservationIgnored var lastBiometricUnlock: Date?
    @ObservationIgnored var lockWatchdog: Task<Void, Never>?
    @ObservationIgnored let similarityBackfill = SimilarityBackfill()
    /// The Touch ID request the shelf is showing, if any (`AppState+ShelfAuthentication.swift`).
    var shelfAuthentication: ShelfAuthenticationRequest?
    /// Where a hard-matcher `Not a Secret` confirmation originated so only that surface renders it.
    enum SecretConfirmationSurface: Equatable {
        case shelf
        case pinnedWindow
        case clipWindow
    }

    struct HardSecretConfirmation: Equatable, Identifiable {
        let id = UUID()
        let clipID: UUID
        let surface: SecretConfirmationSurface
    }

    /// Pending in-shelf confirmation before unmasking a hard-matcher secret (`AppState+SecretChoices.swift`).
    var shelfHardSecretConfirmation: HardSecretConfirmation?
    @ObservationIgnored var hardSecretConfirmationContinuation: CheckedContinuation<Bool, Never>?
    @ObservationIgnored var decodePopoverKeys: DecodePopoverKeys?
    @ObservationIgnored var shelfAuthenticationContinuation: CheckedContinuation<Bool, Never>?
    /// How many system authentication dialogs (the password) are up for something the shelf asked for.
    @ObservationIgnored var systemAuthenticationDialogs = 0
    var searchText = ""
    /// Non-nil when `searchText` was populated programmatically (e.g., widget or `pesto://show`), so pressing Return
    /// or Cancel without editing does not record clip text into recent searches.
    @ObservationIgnored var programmaticSearchText: String?
    /// `true` when the search field is visible and active in the CommandBar.
    /// Written by the keyboard monitor (type-to-search) and by the CommandBar itself.
    var isSearchActive = false {
        didSet {
            if !isSearchActive {
                showsCustomDateRange = false
            }
        }
    }

    var selectedCollectionID: UUID? {
        didSet {
            if selectedCollectionID != nil { showPinnedOnly = false }
        }
    }

    var showPinnedOnly = false {
        didSet {
            if showPinnedOnly { selectedCollectionID = nil }
        }
    }

    /// A clip the shelf should focus once it shows it: Show in History from a learned rule (ADR 0003).
    var pendingFocusClipID: UUID?
    /// Locked collections opened with Touch ID or the password since the shelf last closed (ADR 0003).
    var openedLockedCollections: Set<UUID> = []
    var hasAccessibilityPermission = false
    var isWelcomeOpen = false
    let welcomePractice = WelcomePractice()
    /// How far the block above the row (the banners, then the command bar) passes its budget
    /// (`ShelfHeight.commandBlock`), as the shelf measured it. The panel grows by it, so the cards and what sits under
    /// them keep their place (a banner once pushed the Undo offer below the panel's edge). Views never read it.
    @ObservationIgnored var shelfTopOverflow: CGFloat = 0 {
        didSet { if shelfTopOverflow != oldValue { onShelfBannerHeightChange?() } }
    }

    @ObservationIgnored var onShelfBannerHeightChange: (() -> Void)?
    /// The app chips switched on; a clip from any of them stays. Cleared when the shelf closes.
    var appChipFilter: Set<String> = []
    /// The app chips each window's bar shows, in order, for ⌥⌘[ and ⌥⌘]. Written by that window's command bar; not
    /// observed, so the grid is not redrawn when the row changes. Per window, because the shelf and the floating window
    /// can show different orders.
    @ObservationIgnored var appChipLists = HostValues<[SourceApp]>([])
    @ObservationIgnored var frontmostAppBundleID: String?
    @ObservationIgnored var frontmostAppName: String?
    var isScreenBeingShared = false {
        didSet { if isScreenBeingShared != oldValue { onContentCoverChanged?() } }
    }

    /// Hide Contents Now: set from the menu-bar item, the Hide Clip Contents intent or a Focus filter.
    var isContentHiddenManually = false {
        didSet { if isContentHiddenManually != oldValue { onContentCoverChanged?() } }
    }

    /// Set by the delegate when it keeps a widget snapshot, which holds no clip while contents are covered (ADR 0023).
    @ObservationIgnored var onContentCoverChanged: (() -> Void)?

    func isContentCovered(screenSharingPrivacy: Bool) -> Bool {
        ContentCover.isCovered(
            manual: isContentHiddenManually, settingOn: screenSharingPrivacy, shareDetected: isScreenBeingShared
        )
    }

    /// Set by the delegate: the person says the share the detector saw has ended.
    @ObservationIgnored var onShareEndedByPerson: (() -> Void)?
    @ObservationIgnored var onShelfClosedForShare: (() -> Void)?

    /// Show Clip Contents, from the menu bar, the shelf or Settings: lifts what was hidden by hand and what a share
    /// covered. The keyboard shortcut, Shortcuts and a Focus only lift the first: pressed blind or run by themselves,
    /// they could uncover the clips in the middle of a share (ADR 0003).
    func showClipContents() {
        isContentHiddenManually = false
        onShareEndedByPerson?()
    }

    /// `true` while the user is dragging a card out of the overlay.
    /// Guards the click-outside handler so an in-progress drag does not dismiss the panel.
    var isDragging = false
    /// UUID of the clipboard item currently being dragged within the overlay.
    /// Set on drag-start, cleared on drag-end. Used by collection chip drop handlers
    /// to identify the item without relying on custom UTType registration.
    var draggingItemID: UUID? {
        didSet { if draggingItemID != nil { onClipDragStarted?() } }
    }

    /// Set by the shelf's window controller: a clip drag began, so the shelf gets out of its way.
    @ObservationIgnored var onClipDragStarted: (() -> Void)?
    @ObservationIgnored var onDragEnded: (() -> Void)?
    @ObservationIgnored var onPinnedDragEnded: (() -> Void)?
    /// UUID of the pinboard collection chip currently being dragged horizontally to reorder.
    var draggingPinboardID: UUID? {
        didSet { if oldValue != nil, draggingPinboardID == nil { pinboardDragEnded() } }
    }

    @ObservationIgnored var pinboardDragWatchdog: (token: UInt64, task: Task<Void, Never>?) = (0, nil)

    /// `true` while the inline collection name editor in CommandBarView is active.
    /// Gates the global key monitor so typing routes to the editor, not search.
    var isEditingCollection = false

    /// Set to open the inline collection creator. Lives here (not as `@State` in
    /// CommandBarView) so ⌘N from the grid's key coordinator can trigger it too.
    var isCreatingCollection = false {
        didSet { if !isCreatingCollection { pendingNewCollectionClipIDs = [] } }
    }

    /// The clips a New Collection from a card's menu, or a clip dropped on the + button, will move into the new
    /// collection when its name is confirmed. Emptied when the creator closes.
    var pendingNewCollectionClipIDs: [UUID] = []

    /// A clip dropped on the + button opens the creator holding it; any drop ends the drag, or the shelf would keep
    /// treating a click outside as part of one.
    func takeDroppedClipForNewCollection() -> Bool {
        defer {
            draggingItemID = nil
            isDragging = false
        }
        guard let itemID = draggingItemID, !isHistoryLockedNow() else { return false }
        pendingNewCollectionClipIDs = [itemID]
        isCreatingCollection = true
        return true
    }

    /// A clip dropped on the Pinned chip pins and uncollects it (with Undo) so it appears under Pinned, while honoring
    /// history and collection locks and refusing snippet templates.
    @discardableResult
    func pinDroppedClip(in context: ModelContext) -> Bool {
        defer {
            draggingItemID = nil
            isDragging = false
        }
        guard let itemID = draggingItemID, !isHistoryLockedNow() else { return false }
        var descriptor = FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.id == itemID })
        descriptor.fetchLimit = 1
        guard let item = try? context.fetch(descriptor).first else { return false }
        guard !item.isTemplate else { return false }
        guard collectionLock.admits(collectionID: item.collectionID, in: selectedCollectionID) else { return false }
        if !item.isPinned || item.collectionID != nil {
            clipEditor(context: context).edit(item) {
                $0.isPinned = true
                $0.collectionID = nil
            }
        }
        return true
    }

    /// Mirrors `PasteboardWatcher.isPaused`. Toggled via the menu bar; the menu bar reads
    /// this to show the current state without crossing an actor boundary on every render.
    var isCapturingPaused = false

    // MARK: - Search filters (active only while isSearchActive == true)

    typealias SearchDateFilter = PestoCore.SearchDateFilter

    /// Single value holding all active search filters (`ShelfSearchFilters`), kept separate from `searchText`.
    var searchFilters = ShelfSearchFilters()

    /// Clipboard types selected by the filter bar chips. Empty = all types shown.
    var searchTypeFilter: Set<String> {
        get { searchFilters.types }
        set { searchFilters.types = newValue }
    }

    /// Date range selected in the filter bar. `.all` = no date constraint.
    var searchDateFilter: SearchDateFilter {
        get { searchFilters.date }
        set { searchFilters.date = newValue }
    }

    /// Whether the inline custom date range picker row is visible beneath the filter bar.
    var showsCustomDateRange: Bool {
        get { searchFilters.showsCustomDateRange }
        set { searchFilters.showsCustomDateRange = newValue }
    }

    /// Source app bundle IDs selected in the filter bar. Empty = all sources shown.
    var searchSourceFilter: Set<String> {
        get { searchFilters.sources }
        set { searchFilters.sources = newValue }
    }

    /// Per-session opt-in to surface NSFW-flagged items in search results. Reset on
    /// search deactivation so the user is never surprised by hidden content next time.
    var showHiddenNSFW: Bool {
        get { searchFilters.showHiddenNSFW }
        set { searchFilters.showHiddenNSFW = newValue }
    }

    /// Filter bar "Sensitive" chip: show only clips marked sensitive, including ones the shelf otherwise hides.
    var searchSensitiveOnly: Bool {
        get { searchFilters.sensitiveOnly }
        set { searchFilters.sensitiveOnly = newValue }
    }

    /// Filter bar "Other Devices" chip: show only clips copied on another device.
    var searchRemoteOnly: Bool {
        get { searchFilters.remoteOnly }
        set { searchFilters.remoteOnly = newValue }
    }

    /// Where Tab has the keyboard in the filter bar (`FilterChipCursor`); nil is the search field.
    var filterChipCursor: Int?
    @ObservationIgnored var handleTokenAutocompleteKey: ((UInt16) -> Bool)?
    /// The chips on screen, in order, as the keyboard can act on them. Set by the command bar.
    @ObservationIgnored var filterChipActions: [FilterChipAction] = []
    @ObservationIgnored var askTask: Task<Void, Never>?
    var isAsking = false
    var lastAsk: AskPestoQuery? // Ask is put away while what it applied is still in place (`offersAsk`).
    @ObservationIgnored var askGeneration = 0

    /// When the shelf last closed; `ShelfContextPolicy` decides from it whether the next open starts from All.
    @ObservationIgnored var shelfClosedAt: Date?
    /// Whether the most recent open crossed `ShelfContextPolicy.memory` and reset context.
    @ObservationIgnored var shelfContextWasStale = false

    let hotkeyController = HotkeyController()
    let pasteCoordinator = PasteCoordinator()

    /// Set by AppDelegate after containers are initialized.
    @ObservationIgnored var historyContainer: ModelContainer?
    /// Sync (ADR 0017): built at launch by `startSyncIfNeeded`; nil in a launch that uses no system integrations.
    var syncController: SyncController?
    /// The single writer for deleting and clearing history. Set once storage is up.
    @ObservationIgnored var storageService: StorageService?
    /// The version of a scheduled update Sparkle found while nobody was looking (shown in the status menu).
    @ObservationIgnored var availableUpdateVersion: String?
    /// Sparkle holds its user-driver delegate weakly, so the app state keeps this one.
    @ObservationIgnored lazy var updateReminders = UpdateReminders(appState: self)
    /// True while the key-missing dialog is up or ended in Quit: quitting must not run Clear on Quit then.
    @ObservationIgnored var isEncryptionKeyUnresolved = false
    /// Set when the keychain was locked on a first run: the welcome has it unlocked before it makes the key.
    @ObservationIgnored var welcomeKeychain: KeychainPageController.Asker?
    /// False when storage fell back to memory: nothing of this session survives a quit, and no backup may be written.
    @ObservationIgnored var storeIsOnDisk = true
    /// How long a pasted secret stays on the pasteboard if nothing else is copied; a test shortens it.
    @ObservationIgnored var secretClearDelay: Duration = .seconds(30)
    @ObservationIgnored var secretClearTask: Task<Void, Never>?
    var pendingSettingsSection: String?
    /// A backup file opened from Finder, until a restore sheet takes it.
    var pendingRestoreFile: URL?
    /// Bumped by the `walkShelfToEnd` UI-test command; the grid walks its focus to the last clip.
    var uiTestWalkRequest = 0
    /// Set by the `bench…` UI-test commands; the grid runs the named drive.
    var uiTestBench: UITestBenchRequest?
    /// The lost-key recovery window and its delegate, kept alive while it is on screen.
    @ObservationIgnored var keyRecoveryWindow: (NSWindow, KeyRecoveryWindowCloser)?
    /// The installed apps the shelf offers to import from, until the person answers; empty when there is no offer.
    var importOffer: [ImportSource] = []
    /// The clipboard managers found installed, for the Found on this Mac card in Settings. Filled by
    /// `refreshInstalledImportSources()`: a view's own `.task` never ran for the empty card.
    var installedImportSources: [ImportSource] = []
    /// A Settings row to scroll to and flash once the pane is showing (the banner's Choose… takes the person there).
    var pendingSettingsRow: String?
    /// What each app's import brought in during this session; not remembered, because a newer library can be imported
    /// tomorrow and a stored flag would then be wrong.
    var importedThisSession: [ImportSource: Int] = [:]
    /// Set when the offer is accepted; Settings, Data starts that import once it is showing.
    var pendingImportSource: ImportSource?
    var pendingSnippetSeed: UUID?
    var shelfSuggestion: ShelfSuggestionPresentation?
    @ObservationIgnored var shelfSuggestionFacts: ShelfSuggestionFacts?
    @ObservationIgnored var usageHabits = UsageHabits()
    @ObservationIgnored var shelfPasteTally: [UUID: Int] = [:]
    @ObservationIgnored var shelfFactsProvider: (@Sendable () async -> ShelfSuggestionFacts?)?
    @ObservationIgnored var shelfSuggestionDwellTask: Task<Void, Never>?
    @ObservationIgnored var isShelfOpenDwellPending = false
    @ObservationIgnored var focusedClipID: UUID?
    @ObservationIgnored var clipboardAppDetector: any ClipboardAppDetecting = ClipboardAppDetection.forThisLaunch()
    /// Whether Sparkle checks for updates automatically (set only when the updater runs).
    @ObservationIgnored var automaticUpdateChecks: (get: () -> Bool, set: (Bool) -> Void)?
    /// Reads and sets whether Sparkle installs a found update by itself (on quit) instead of asking.
    @ObservationIgnored var automaticUpdateInstalls: (get: () -> Bool, set: (Bool) -> Void)?
    /// An update Sparkle has downloaded and will install when Pesto quits; the menu and General offer it.
    var stagedUpdate: StagedUpdate?
    /// When Sparkle last finished looking for an update; Settings shows it beside Check Now.
    var lastUpdateCheck: Date?
    /// ⌃N slots already warned about, so a refresh does not repeat the banner.
    @ObservationIgnored var warnedHotkeySlots: Set<Int> = []
    @ObservationIgnored var pasteboardWatcher: PasteboardWatcher?
    @ObservationIgnored var clipboardBeforeLastItemWrite = ""
    let ownWrites = OwnWriteGate()

    func attempt(_ failureMessage: String.LocalizationValue, _ body: () throws -> Void) {
        do { try body() } catch { report(String(localized: failureMessage), error: error) }
    }

    func attempt(_ failureMessage: String.LocalizationValue, _ body: () async throws -> Void) async {
        do { try await body() } catch { report(String(localized: failureMessage), error: error) }
    }

    func dismissUserError() {
        userErrorDismissal?.cancel()
        lastUserError = nil
    }

    private func report(_ message: String, error: any Error) {
        Logger(subsystem: AppIdentity.logSubsystem, category: "UserError")
            .error("\(message, privacy: .public): \(error.localizedDescription, privacy: .public)")
        guard error is HistoryLockedError else { return showUserMessage(message) }
        checkAndApplyBiometricLock(closesTextEditor: false)
        showUserMessage(error.localizedDescription)
    }

    /// Shows a message in the shelf's banner and speaks it. `lasting` keeps it for a person who was not looking when it
    /// happened (a copy refused while the shelf was closed); the default is long enough to read.
    func showUserMessage(_ message: String, lasting: Duration? = nil) {
        lastUserError = message
        Announcer.announce(message, priority: .high)
        scheduleUserErrorDismissal(after: lasting ?? Self.defaultUserMessageDuration)
    }

    /// Long enough to read a sentence, and longer while VoiceOver is speaking it (WCAG 2.2.1).
    static var defaultUserMessageDuration: Duration {
        .seconds(NSWorkspace.shared.isVoiceOverEnabled ? 20 : 10)
    }

    private func scheduleUserErrorDismissal(after duration: Duration) {
        userErrorDismissal?.cancel()
        userErrorDismissal = Task { [weak self] in
            try? await Task.sleep(for: duration)
            guard !Task.isCancelled else { return }
            self?.lastUserError = nil
        }
    }

    /// The pointer is on the banner: it stays while it is being read.
    func holdUserError() {
        userErrorDismissal?.cancel()
        userErrorDismissal = nil
    }

    /// The pointer left: the banner goes after a short grace, not at once.
    func releaseUserError(after grace: Duration = .seconds(4)) {
        guard lastUserError != nil else { return }
        scheduleUserErrorDismissal(after: grace)
    }

    @discardableResult
    func writeToPasteboard<Result>(_ body: (NSPasteboard) -> Result) -> Result {
        ownWrites.write(to: AppPasteboard.general, body)
    }

    /// Why the shelf is closing, set by `close(_:)` and taken once by `AppDelegate.handleOverlayHidden()`.
    @ObservationIgnored private var pendingExit: ShelfExit?

    /// Closes the shelf for a reason. Everything that closes it goes through here, so the hide handler always knows
    /// whether to paste, run something or do nothing. Closing a shelf that is already closed with nothing to do is a
    /// no-op: `isOverlayVisible`'s `didSet` runs the hide handler on every assignment of `false`, and a second run
    /// would clear an exit that was about to be used.
    func close(_ exit: ShelfExit = .dismissed) {
        guard isOverlayVisible || exit.actsWhenAlreadyClosed else { return }
        cancelAsk()
        cancelHardSecretConfirmation(for: .shelf)
        shelfDidClose()
        openedLockedCollections = []
        pendingFocusClipID = nil
        pendingExit = exit
        isOverlayVisible = false
    }

    /// The reason for the close that is being handled; a close that left none was a dismissal.
    func takePendingExit() -> ShelfExit {
        defer { pendingExit = nil }
        return pendingExit ?? .dismissed
    }

    /// Called when the user taps the Settings gear button inside the overlay.
    /// Wired by AppDelegate to hide the overlay then open the Settings window.
    @ObservationIgnored var openSettingsFromOverlay: (@MainActor () -> Void)?
    @ObservationIgnored var menuBarIconIsOnScreen: (@MainActor () -> Bool)?
    /// Shows the fill-in prompt for a snippet and answers nil when it is cancelled (set by the delegate).
    @ObservationIgnored var askFillIns: (@MainActor (String, [SnippetField], SnippetFills) async -> SnippetFills?)?
    /// Confirms unmasking a hard-matcher secret clip (card number, key, token, or password hash). Nil uses the
    /// in-shelf confirmation card (or window sheet for Clip Details).
    @ObservationIgnored var confirmHardSecretOverride: (@MainActor (Bool) -> Bool)?
    /// Returns the Clip Details window when open, so window-modal sheets attach directly to it.
    @ObservationIgnored var clipWindow: (@MainActor () -> NSWindow?)?
    /// Floats a notice that does not need the shelf (set by the delegate).
    @ObservationIgnored var showToast: (@MainActor (StatusToast) -> Void)?
    @ObservationIgnored var openFloatingWindowFromOverlay: (@MainActor () -> Void)?
    var revealedCoverIDs: Set<UUID> = []
    var revealedSecretIDs: Set<UUID> = []
    var openTextEditClipID: UUID?
    var isNewClipOpen = false
    /// Opens the Clip window; the flag says the clip's secret is shown on its card now, so its text may be edited.
    @ObservationIgnored var openTextEditor: (@MainActor (ClipboardItem, Bool) -> Void)?
    /// Closes the Edit Text window and drops its draft: the History Lock calls it. Set by the delegate.
    @ObservationIgnored var closeTextEditor: (@MainActor () -> Void)?
    /// Opens the New Clip window targeting an optional manual collection (or All when nil). Set by the delegate.
    @ObservationIgnored var openNewClip: (@MainActor (UUID?) -> Void)?
    /// Opens the New Snippet window. Set by the delegate.
    @ObservationIgnored var openNewSnippet: (@MainActor () -> Void)?
    /// Closes the New Clip / New Snippet window when History Lock engages. Set by the delegate.
    @ObservationIgnored var closeNewClip: (@MainActor () -> Void)?
    /// Exports a collection to a file the person chooses; closes the shelf first when it is open. Set by the delegate.
    @ObservationIgnored var exportCollection: (@MainActor (UUID) -> Void)?
    /// A collection was locked or unlocked on this Mac: the widget's snapshot is written again without it (ADR 0003).
    @ObservationIgnored var collectionLockChanged: (@MainActor () -> Void)?
    /// Asks for a collection file and imports it; closes the shelf first when it is open. Set by the delegate.
    @ObservationIgnored var importCollection: (@MainActor () -> Void)?
    @ObservationIgnored var resumeCapturing: (@MainActor () -> Void)?
    /// Opens the About window; set by the app delegate. Settings' General pane has the button for it.
    @ObservationIgnored var openAbout: (@MainActor () -> Void)?
    /// Opens the shelf on one clip, with no search or filter in the way (set by the app delegate).
    @ObservationIgnored var showClipInShelf: (@MainActor (UUID) -> Void)?
    @ObservationIgnored var showWelcome: (@MainActor () -> Void)?
    /// Asks Sparkle to check now; nil where there is no updater (tests, a build without one).
    @ObservationIgnored var checkForUpdates: (@MainActor () -> Void)?
    /// Pastes a clip without touching the shelf (the floating window's tap); set by the app delegate.
    @ObservationIgnored var pasteInPlace: (@MainActor (ClipboardItem) -> Void)?
    @ObservationIgnored var onboardingCompleted: (@MainActor () -> Void)?
    @ObservationIgnored var prepareWelcomeSamples: (@MainActor () -> Void)?
    /// Set by the app delegate once storage is up; the privacy pane reads and clears through these.
    @ObservationIgnored var privacySnapshot: (@MainActor () async -> PrivacySnapshot?)?
    @ObservationIgnored var clearEverything: (@MainActor () async throws -> Int)?
    /// The tag and app chips of the command bar, counted on the storage actor.
    @ObservationIgnored var commandBarSuggestions: (@MainActor () async -> CommandBarSuggestions?)?

    // Action to run in the hide(completion:) block after the overlay panel finishes its
    // exit animation. Used by the Settings button so it fires only after the overlay is gone.

    /// Non-nil while a multi-item paste stack is active.
    /// `⇧⌘V` advances through items instead of opening the overlay.
    var activeStack: PasteStack?
    @ObservationIgnored var cancelActiveStack: (() -> Void)?
    @ObservationIgnored var cancelFillInPrompt: (() -> Void)?

    // MARK: - AI actions

    @ObservationIgnored var aiCoordinator = AIActionCoordinator()
    var aiResult: AIResult? {
        didSet { handleAIResultChange() }
    }

    /// The long text being summarized a part at a time (`AppState+AIParts`); in memory only while the panel is open.
    @ObservationIgnored var aiRun: AIRun?
    @ObservationIgnored var aiTask: Task<Void, Never>?
    @ObservationIgnored var aiPartTask: Task<Void, Never>?
    @ObservationIgnored var aiRunGeneration: UInt64 = 0
    @ObservationIgnored var aiPartGeneration: UInt64 = 0
    @ObservationIgnored var onAIResultCleared: (() -> Void)?

    var aiIsLoading = false {
        didSet { handleAILoadingChange() }
    }

    @ObservationIgnored var onAIResult: ((AIResult) -> Void)?
    @ObservationIgnored var onAILoading: (() -> Void)?

    init() {
        if RuntimeConfiguration.current.mode == .uiTest, RuntimeConfiguration.current.aiFixture {
            aiCoordinator = AIActionCoordinator(
                availability: { .available },
                complete: { _, message in "Summary: " + message.prefix(24) },
                budget: { 300 }
            )
        }
        hasAccessibilityPermission = AccessibilityAccess.isTrusted
        authenticationAvailability = UserAuthenticator.current.availability
    }

    isolated deinit {
        pinboardDragWatchdog.task?.cancel()
        hardSecretConfirmationContinuation?.resume(returning: false)
        hardSecretConfirmationContinuation = nil
        shelfAuthenticationContinuation?.resume(returning: false)
        shelfAuthenticationContinuation = nil
    }

    /// Observation notifies on every assignment, equal value or not, and this runs on a timer while the shelf is
    /// open: only a change may be assigned.
    func recheckAccessibility() {
        let trusted = AccessibilityAccess.isTrusted
        guard trusted != hasAccessibilityPermission else { return }
        hasAccessibilityPermission = trusted
        if trusted { AppDefaults.store.set(true, for: Setting.hadAccessibility) }
    }

    /// Refreshes biometric availability off the main thread (`canAuthenticate()` is synchronous, ~15 ms).
    func refreshAuthenticationAvailability(
        using authenticator: any UserAuthenticating = UserAuthenticator.current
    ) async {
        let current = await Task.detached(priority: .utility) { authenticator.availability }.value
        if current != authenticationAvailability { authenticationAvailability = current }
    }
}
