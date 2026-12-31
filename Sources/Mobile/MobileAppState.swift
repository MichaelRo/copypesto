// SPDX-License-Identifier: MIT
import AuthenticationServices
import CryptoKit
import Foundation
import Observation
import PestoCore
import PestoCoreNetworking
import SwiftData
import UIKit

/// What the iPhone and iPad app holds for its views: the opened store and the services on it (ADR 0020).
@MainActor
@Observable
final class MobileAppState: ClipboardShortcutHandling {
    struct Notice: Equatable {
        let text: String
        let isProblem: Bool
    }

    private(set) var historyContainer: ModelContainer?
    private(set) var historyStore: HistoryStore?
    private(set) var storageService: StorageService?
    /// False when the disk store would not open and the history lives in memory until the app quits.
    private(set) var storeIsOnDisk = false
    /// True when the disk store could not open because device storage is full.
    private(set) var storeFailedOutOfSpace = false
    private(set) var hasBooted = false
    /// True while initial launch work (migrations, pruning, debug seeding) is still running so an empty grid shows a
    /// brief spinner instead of flashing "No Clips Yet".
    private(set) var isBootstrapping = false
    /// Non-nil when the encryption key is missing, wrong, or unreachable while encrypted rows exist (ADR 0002).
    private(set) var keyRecoveryState: KeyStartupDecision?
    @ObservationIgnored private var pendingBootEnvironment: (() -> StorageEnvironment)?
    /// The last thing done or refused, shown as a banner for a few seconds.
    var notice: Notice?
    /// The newest action Undo can take back, offered in a banner after a delete (ADR 0008).
    var undoOffer: UndoLabel?
    /// Words the Undo banner says instead of the action's own (a snippet save that left no placeholder, ADR 0016).
    var undoOfferNote: String?
    /// The clipboard's change count offered as "Add what you copied" (`MobileAppState+ClipboardOffer.swift`).
    var clipboardOfferCount: Int?
    /// When Pesto last put a clip on the clipboard, for the copied-then-left count (`UsageEvidence`).
    @ObservationIgnored var lastClipCopyAt: Date?
    var automaticCaptureStatus: AutomaticCaptureStatus
    var hasSupportedPasteboardContent = false
    /// Change count already consumed (copied from Pesto, pasted via toolbar/banner, or auto-added) so the toolbar
    /// PasteButton stays hidden until a fresh external copy increments `UIPasteboard.changeCount`.
    @ObservationIgnored var consumedPasteboardChange: Int?
    /// Counts saved text edits; the grid reads it to draw an edited card again (`MobileAppState+TextEdit.swift`).
    var textEdits = 0
    /// Counts explicit user/shortcut/inbox additions so `LibraryGrid` resorts and scrolls duplicates to the top without
    /// breaking `GridOrder`'s tap-to-copy freeze.
    var explicitAddRevision = 0
    /// The save of a draft left by closing its editor, chained so two closes save in order.
    @ObservationIgnored var pendingTextEditSave: Task<Void, Never>?
    /// Sync with the person's other devices, once the history is open (`MobileAppState+Sync.swift`).
    var sync: MobileSync?
    /// The apps a Mac's clips came from, with their icons and colors (ADR 0017), read from the sync folder.
    let sourceApps = SourceAppCatalogStore()
    var peerDeviceNames: [String: String] {
        guard !isHistoryLocked else { return [:] }
        #if DEBUG || PESTO_TEST_HOOKS
        if RuntimeConfiguration.current.mode == .uiTest, RuntimeConfiguration.current.seed == .realistic {
            return [RealisticSeed.handoffDeviceID: "Mac Studio"]
        }
        #endif
        #if DEBUG
        if MobileSeed.showsMarketingHandoff { return [MarketingSeed.handoffDeviceID: "Mac"] }
        if MobileSeed.showsTeaserHandoff { return [TeaserDevicesSeed.handoffDeviceID: "Mac"] }
        #endif
        return sync?.peerDeviceNames ?? [:]
    }

    let secretReveal: SecretReveal
    let historyLock: MobileHistoryLock
    /// A widget link that arrived while the history was locked, opened once it is unlocked.
    @ObservationIgnored var heldLink: URL?
    #if DEBUG || PESTO_TEST_HOOKS
    /// Isolated real-hardware keyboard stage-timing report populated when `PESTO_UITEST_BENCH_KEYBOARD=1`.
    var keyboardBenchReport: String?
    #endif
    /// The launch migrations, so a test can wait for them before it removes its store.
    @ObservationIgnored private(set) var launchWork: Task<Void, Never>?
    @ObservationIgnored var noticeDismissal: Task<Void, Never>?
    @ObservationIgnored var undoOfferDismissal: Task<Void, Never>?
    /// The running pass over the share extension's inbox (`MobileAppState+Inbox.swift`), so two never overlap.
    @ObservationIgnored var inboxDrain: Task<InboxDrain.Report?, Never>?
    /// Where the AutoFill set is kept (`MobileAppState+QuickInsert.swift`); nil in a hosted test until it names one.
    @ObservationIgnored var quickInsert: QuickInsertTarget? = .current
    @ObservationIgnored var quickInsertRewrite: Task<Void, Never>?
    @ObservationIgnored var quickInsertWrites: Task<Void, Never>?
    /// Apart from `quickInsertWrites`: the set is usable, and the widget can be written, before the pictures are made.
    @ObservationIgnored var quickInsertPictures: Task<Void, Never>?
    /// What the pictures were last brought in line with; nil while they are behind the set.
    @ObservationIgnored var quickInsertPicturesUse: QuickInsertPicturesUse?
    @ObservationIgnored var quickInsertGeneration: UInt64 = 0
    @ObservationIgnored var quickInsertNeedsWrite = false
    @ObservationIgnored var quickInsertBackfillDelay: Duration = .seconds(2)
    @ObservationIgnored var quickInsertObserver: (any NSObjectProtocol)?
    @ObservationIgnored var shareCollectionsObserver: (any NSObjectProtocol)?
    @ObservationIgnored var shareCollectionsWrite: Task<Void, Never>?
    @ObservationIgnored var shareCollectionsGeneration: UInt64 = 0
    @ObservationIgnored var shareCollectionsOverride: ShareCollectionsTarget?
    @ObservationIgnored var lastQuickInsertSet: QuickInsertSet?
    @ObservationIgnored let quickInsertTextCache = QuickInsertSelection.CleanTextCache()
    @ObservationIgnored var quickInsertThumbSync: (
        @Sendable (QuickInsertSet, ModelContainer, QuickInsertThumbStore, SymmetricKey) async -> Void
    )?
    @ObservationIgnored var quickInsertPictureSync: (
        @Sendable (QuickInsertSet, ModelContainer, QuickInsertPictureStore, SymmetricKey) async -> Void
    )?
    @ObservationIgnored var isProtectedDataAvailable: @MainActor () -> Bool = {
        UIApplication.shared.isProtectedDataAvailable
    }

    /// The last clip a widget link copied, so the library shows it (`MobileAppState+WidgetLink.swift`).
    var linkedClip: LinkedClip?
    /// Deep-link target into Settings or Quick Insert setup (`MobileAppState+WidgetLink.swift`).
    var linkedSettings: LinkedSettings?
    /// Search query handed off by `SearchPestoIntent`, consumed once the library is unlocked.
    var shortcutSearchQuery: String?
    /// Hands a link clip's web address to the browser; a test records it instead.
    @ObservationIgnored var openExternally: @MainActor (URL) -> Void = { UIApplication.shared.open($0) }
    /// Where the widget's snapshot is kept (`MobileAppState+Widget.swift`); nil in a hosted test until it names one.
    @ObservationIgnored var widget: WidgetTarget? = .current {
        didSet { rebuildWidgetKeeper() }
    }

    @ObservationIgnored var backgroundWork = BackgroundWork.system
    @ObservationIgnored var backupKeyStore = MobileAppState.makeBackupKeyStore()
    @ObservationIgnored var linkPreviewLoader = LinkPreviewLoader()
    /// The first-run welcome is up (`MobileAppState+Welcome.swift`).
    var showsWelcome = false
    /// True while the welcome on screen is the one-time first-run welcome (never set for Show Welcome Screen).
    @ObservationIgnored var welcomeIsFirstRun = false
    /// The welcome's Turn On Sync asked the library to open the sync flow once the welcome has gone.
    @ObservationIgnored var syncSetUpRequested = false
    @ObservationIgnored var welcomeAgainRequested = false
    /// The one-time AutoFill tip is on screen (`MobileAppState+AutoFillTip.swift`).
    var offersAutoFillTip = false
    /// The one-time "Add copies when Pesto opens" banner, with how many copies were added by hand.
    var addCopiesTipCount: Int?
    @ObservationIgnored var quickInsertStatus = QuickInsertStatus()
    /// Asks iOS to turn AutoFill on and says whether the person agreed; a test answers itself.
    @ObservationIgnored var asksForAutoFill: @MainActor () async -> Bool = {
        await ASSettingsHelper.requestToTurnOnCredentialProviderExtension()
    }

    /// What Decode JWT read, shown in a sheet; memory only, gone with the lock, a clear and leaving the foreground.
    var decodedJWT: JWTDecodeResult?
    /// The clip `decodedJWT` was read from, so editing or re-marking another clip never closes its sheet.
    @ObservationIgnored var decodedJWTClipID: UUID?
    /// An AI action's answer, shown in a sheet while `showsAI` (`MobileAppState+AI.swift`); memory only.
    var aiResult: AIResult?
    var aiIsLoading = false
    var showsAI = false
    @ObservationIgnored var aiCoordinator = MobileAppState.makeAICoordinator()
    /// What the menus ask before offering an action; a test names its own.
    @ObservationIgnored var aiAvailability: @Sendable () -> AIAvailability = MobileAppState.makeAIAvailability()
    /// Names a question made by Make Question (ADR 0016); a test names its own.
    @ObservationIgnored var questionNamer: SnippetNaming.Completion = AIActionCoordinator.onDevice
    @ObservationIgnored var aiSupportsVision: @Sendable () -> Bool = { AppleIntelligenceClient.supportsVision }
    @ObservationIgnored var aiTask: Task<Void, Never>?
    @ObservationIgnored var aiRunGeneration: UInt64 = 0
    @ObservationIgnored let similarityBackfill = SimilarityBackfill()
    /// A snippet that asks for values before it is copied (`MobileAppState+Snippets.swift`).
    var pendingFill: SnippetFillRequest?
    /// A `.pesto` collection file waiting for confirmation before importing (`MobileAppState+Transfer.swift`).
    var pendingCollectionImport: PendingCollectionImport?
    /// A hard-matcher secret clip waiting for explicit user warning confirmation before Face ID / passcode unmasking.
    var pendingHardSecretOverrideID: UUID?
    @ObservationIgnored var collectionImportPreparationTask: Task<Void, Never>?
    @ObservationIgnored var collectionImportTask: Task<Void, Never>?
    @ObservationIgnored var collectionImportCleanupTask: Task<Void, Never>?
    @ObservationIgnored var heldSecurityScopedURL: URL?
    @ObservationIgnored var retentionPolicy: @Sendable () -> RetentionPolicy = {
        RetentionPolicy.fromDefaults(AppDefaults.store)
    }

    @ObservationIgnored var retentionSchedule = RetentionSchedule()
    @ObservationIgnored var retentionStore: @MainActor (StorageService) -> any RetentionStore = {
        StorageRetentionStore(service: $0)
    }

    @ObservationIgnored var saveChanges: @MainActor (ModelContext) throws -> Void = { try $0.saveOrRollback() }

    @ObservationIgnored var pendingTextArrivals: [UUID: String] = [:]
    @ObservationIgnored var pendingArrivalTask: Task<Void, Never>?
    @ObservationIgnored var pendingArrivalEpoch = 0
    @ObservationIgnored var drawAgainWaitTimeout: Duration = .seconds(5)
    @ObservationIgnored var drawAgainPollInterval: Duration = .milliseconds(20)
    @ObservationIgnored var drawAgainRefreshStride = 10
    @ObservationIgnored var drawAgainFollowUpInterval: Duration = .milliseconds(100)
    @ObservationIgnored var drawAgainFollowUpTimeout: Duration = .seconds(60)
    #if DEBUG
    @ObservationIgnored var drawnKeyReader: (@MainActor (UUID, ClipboardItem?) -> String?)?
    #endif

    /// How many times the foreground sequence ran (`MobileAppState+Activation.swift`).
    @ObservationIgnored var activationCount = 0
    @ObservationIgnored var isActivated = false
    /// Core's widget snapshot keeper (ADR 0023); created when both `widget` and `historyContainer` are set.
    @ObservationIgnored var widgetKeeper: WidgetSnapshotKeeper?
    #if DEBUG
    @ObservationIgnored var widgetReadHook: (@Sendable () -> Void)?
    #endif
    @ObservationIgnored let defaults: UserDefaults
    @ObservationIgnored let clock: @MainActor () -> Date

    static let noticeDuration: Duration = .seconds(4)
    static let undoOfferDuration = undoOfferDuration(for: LaunchMode.current)

    /// A UI test reaches Undo only after its screenshots and waits; on a loaded simulator that took the eight seconds,
    /// and the tap landed on a banner already leaving.
    static func undoOfferDuration(for mode: LaunchMode) -> Duration {
        mode == .uiTest ? .seconds(30) : .seconds(8)
    }

    init(
        secretReveal: SecretReveal? = nil, historyLock: MobileHistoryLock? = nil,
        defaults: UserDefaults = AppDefaults.store,
        clock: @escaping @MainActor () -> Date = { .now }
    ) {
        self.secretReveal = secretReveal ?? SecretReveal()
        self.historyLock = historyLock ?? MobileHistoryLock()
        self.defaults = defaults
        automaticCaptureStatus = AutomaticCaptureStatus.load(from: defaults)
        self.clock = clock
        self.secretReveal.coverWasRaised = { [weak self] in self?.decodedJWT = nil }
        MobileClipboard.onWrite = { [weak self] pasteboard, defaults in
            self?.noteOwnClipboardWrite(pasteboard: pasteboard, defaults: defaults)
        }
    }

    isolated deinit {
        pendingArrivalTask?.cancel()
        shareCollectionsWrite?.cancel()
        if let quickInsertObserver { NotificationCenter.default.removeObserver(quickInsertObserver) }
        if let shareCollectionsObserver { NotificationCenter.default.removeObserver(shareCollectionsObserver) }
        widgetKeeper?.stop()
        heldSecurityScopedURL?.stopAccessingSecurityScopedResource()
    }

    static var standardOpeners: StorageBoot.Openers {
        .init(
            clips: { try ModelContainerSetup.openClips() },
            inMemory: { try ModelContainerSetup.makeInMemory() }
        )
    }

    func boot(
        openers: StorageBoot.Openers = MobileAppState.standardOpeners,
        environment: (() -> StorageEnvironment)? = nil,
        keyStartupCheck: ((ModelContext) -> KeyStartupDecision)? = nil
    ) {
        guard !hasBooted else { return }
        hasBooted = true
        let boot = StorageBoot.run(openers: openers)
        historyContainer = boot.container
        storeIsOnDisk = boot.isOnDisk
        storeFailedOutOfSpace = boot.isOutOfSpace
        guard let container = boot.container else { return }
        let decision = evaluateKeyStartup(in: ModelContext(container), override: keyStartupCheck)
        if decision == .keychainUnavailable || decision == .keyMissingWithExistingData
            || decision == .keyDoesNotOpenHistory
        {
            BlobEncryption.setMintingLocked(true)
            keyRecoveryState = decision
            pendingBootEnvironment = environment
            return
        }
        finishBoot(container: container, environment: environment)
    }

    @discardableResult
    func retryKeyRecovery(
        keyStartupCheck: ((ModelContext) -> KeyStartupDecision)? = nil,
        relaunchActivate: Bool = true
    )
    -> Bool {
        guard let container = historyContainer, keyRecoveryState != nil else { return false }
        let decision = evaluateKeyStartup(in: ModelContext(container), override: keyStartupCheck)
        guard decision == .ready || decision == .freshInstall else {
            keyRecoveryState = decision
            return false
        }
        BlobEncryption.setMintingLocked(false)
        keyRecoveryState = nil
        let env = pendingBootEnvironment
        pendingBootEnvironment = nil
        finishBoot(container: container, environment: env)
        isActivated = false
        if relaunchActivate, LaunchMode.current.usesSystemIntegrations {
            Task { await activate() }
        }
        return true
    }

    func startEmptyAfterKeyLoss() throws {
        guard let container = historyContainer,
              keyRecoveryState == .keyMissingWithExistingData || keyRecoveryState == .keyDoesNotOpenHistory else
        {
            return
        }
        try UnreadableHistory.discard(in: ModelContext(container))
        CardMedia.clearAnimationCache()
        ItemFootLineView.clearIconCache()
        LockCachePurge.clearAll()
        LinkPreviewImageStore().deleteAll()
        RecognizedTextStore().deleteAll()
        emptyQuickInsert()
        performWidgetEmpty()
        removeShareCollections()
        BlobEncryption.setMintingLocked(false)
        keyRecoveryState = nil
        let env = pendingBootEnvironment
        pendingBootEnvironment = nil
        finishBoot(container: container, environment: env)
        isActivated = false
        if LaunchMode.current.usesSystemIntegrations {
            Task { await activate() }
        }
    }

    private func evaluateKeyStartup(
        in context: ModelContext, override: ((ModelContext) -> KeyStartupDecision)?
    )
    -> KeyStartupDecision {
        if let override { return override(context) }
        guard LaunchMode.current.usesSystemIntegrations else { return .ready }
        return KeyStartupDecision.current(in: context)
    }

    private func finishBoot(container: ModelContainer, environment: (() -> StorageEnvironment)?) {
        let initialLimit = LaunchMode.current == .hostedTests ? nil : 60
        let store = HistoryStore(
            container: container,
            initialFetchLimit: initialLimit,
            isHistoryLocked: { [weak self] in
                self?.isHistoryLockedNow() ?? true
            }
        )
        store.setVisible(!historyLock.isLocked)
        historyStore = store
        var storageEnvironment = environment?() ?? .live(
            rules: ClipboardRules.fromUserDefaults(),
            remoteGIFFetcher: RemoteGIFFetcher.make(isHistoryLocked: { [weak self] in
                await MainActor.run { (self?.isHistoryLockedNow() ?? true) || (self?.showsWelcome ?? true) }
            })
        )
        #if DEBUG
        let launch = RuntimeConfiguration.current
        if launch.mode == .uiTest, launch.seed == .marketing, environment == nil {
            storageEnvironment.sourceApps = MarketingSeed.SourceResolver()
        } else if launch.mode == .uiTest, launch.seed == .teaserDevices, environment == nil {
            storageEnvironment.sourceApps = TeaserDevicesSeed.SourceResolver()
        }
        #endif
        let service = StorageService(modelContainer: container, environment: storageEnvironment)
        storageService = service
        secretReveal.onShowNSFW = { [weak self] id in
            Task { await self?.storageService?.upgradePendingGIFIfNeeded(id: id) }
        }
        service.learnedRules.warmUp()
        if LaunchMode.current != .hostedTests {
            ShareFile.removeAll()
            Self.clearImportStaging()
            HangDiagnostics.shared.start()
        }
        Self.migrateQuickInsertSettingsIfNeeded()
        Self.migrateKeyboardSizeIfNeeded()
        isBootstrapping = true
        launchWork = Task(priority: .utility) {
            defer { self.isBootstrapping = false }
            // Keep LinkPreviewCache disk/Keychain load, launch sealing migrations, and pending analysis completely off
            // `@MainActor` so upgrading over an existing history never freezes the main thread on launch.
            await StorageWork.offMain(priority: .utility) {
                _ = LinkPreviewCache.shared
                await LaunchMigrator.run(LaunchMigration.standard(service: service))
                await service.resumePendingAnalysis()
                try? await service.ensureSnippetsCollection()
            }
            await self.pruneHistory(force: true)
            #if DEBUG || PESTO_TEST_HOOKS
            await MobileSeed.runIfAsked(state: self)
            #endif
            // Start background snapshot readers only after migrations, retention pruning, and seeding settle so
            // SwiftData never faults a row on a concurrent context while startup pruning deletes it.
            self.startQuickInsert(container: container)
            self.startWidget(container: container)
            self.startShareCollections(container: container)
        }
    }

    func activeAnnouncement(dismissedRaw: String) -> AppAnnouncement? {
        AnnouncementPolicy.activeAnnouncement(
            dismissedRaw: dismissedRaw,
            installDate: nil,
            clipCount: historyStore?.items.count ?? 0,
            platform: .iOS,
            isLocked: isHistoryLockedNow(),
            hasOnboarded: AppDefaults.store.value(for: Setting.welcomeShown),
            isUITest: LaunchMode.current == .uiTest
        )
    }

    func dismissAnnouncement(_ announcement: AppAnnouncement) {
        let current = AppDefaults.store.value(for: Setting.dismissedAnnouncementIDs)
        AppDefaults.store.set(
            AnnouncementPolicy.dismissing(announcement.id, in: current),
            for: Setting.dismissedAnnouncementIDs
        )
    }

    func openAnnouncement(_ announcement: AppAnnouncement) {
        if let url = AnnouncementPolicy.safeActionURL(for: announcement) {
            openExternally(url)
        }
        dismissAnnouncement(announcement)
    }
}
