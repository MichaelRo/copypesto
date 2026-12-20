// SPDX-License-Identifier: MIT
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
    private(set) var hasBooted = false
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
    @ObservationIgnored var quickInsertGeneration: UInt64 = 0
    @ObservationIgnored var quickInsertObserver: (any NSObjectProtocol)?
    @ObservationIgnored var lastQuickInsertSet: QuickInsertSet?
    @ObservationIgnored let quickInsertTextCache = QuickInsertSelection.CleanTextCache()
    @ObservationIgnored var quickInsertThumbSync: (
        @Sendable (QuickInsertSet, ModelContainer, QuickInsertThumbStore, SymmetricKey) async -> Void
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
    @ObservationIgnored var widget: WidgetTarget? = .current
    @ObservationIgnored var backgroundWork = BackgroundWork.system
    @ObservationIgnored var backupKeyStore = MobileAppState.makeBackupKeyStore()
    @ObservationIgnored var linkPreviewLoader = LinkPreviewLoader()
    /// The first-run welcome is up (`MobileAppState+Welcome.swift`).
    var showsWelcome = false
    /// The welcome's Turn On Sync asked the library to open the sync flow once the welcome has gone.
    @ObservationIgnored var syncSetUpRequested = false
    @ObservationIgnored var welcomeAgainRequested = false
    /// The one-time AutoFill tip is on screen (`MobileAppState+AutoFillTip.swift`).
    var offersAutoFillTip = false
    /// The one-time "Add copies when Pesto opens" banner, with how many copies were added by hand.
    var addCopiesTipCount: Int?
    @ObservationIgnored var opensAutoFillSettings: @MainActor () async -> Void = AutoFillSettings.open
    /// What Decode JWT read, shown in a sheet; memory only, gone with the lock, a clear and leaving the foreground.
    var decodedJWT: JWTDecodeResult?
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
    @ObservationIgnored var similarityTask: Task<Void, Never>?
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
    /// iOS's last answer to whether a Pesto widget is installed.
    @ObservationIgnored var widgetIsInstalled = false
    @ObservationIgnored var widgetRewrite: Task<Void, Never>?
    @ObservationIgnored var widgetWrites: Task<Void, Never>?
    @ObservationIgnored var widgetObserver: (any NSObjectProtocol)?
    /// What was last written, so a rewrite keeps the thumbnails of the pictures still in it.
    @ObservationIgnored var lastWidgetSnapshot: WidgetSnapshot?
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
        if let quickInsertObserver { NotificationCenter.default.removeObserver(quickInsertObserver) }
        if let widgetObserver { NotificationCenter.default.removeObserver(widgetObserver) }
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
        LockCachePurge.clearAll()
        LinkPreviewImageStore().deleteAll()
        RecognizedTextStore().deleteAll()
        emptyQuickInsert()
        if let widget, widgetIsInstalled || widget.file.exists { performWidgetEmpty() }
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
        let blobCount = (try? context.fetchCount(FetchDescriptor<ClipboardBlob>())) ?? 0
        let previewCount = (try? context.fetchCount(FetchDescriptor<ClipboardItem>(
            predicate: #Predicate { $0.previewCiphertext != nil }
        ))) ?? 0
        let presence = BlobEncryption.keyPresence()
        let canaryOpens: Bool? = presence == .present ? Self.keyOpensSomeHistory(in: context) : nil
        return KeyStartupDecision.evaluate(
            presence: presence, encryptedRowCount: blobCount + previewCount, canaryOpens: canaryOpens
        )
    }

    private static func keyOpensSomeHistory(in context: ModelContext) -> Bool? {
        var descriptor = FetchDescriptor<ClipboardItem>(
            predicate: #Predicate { $0.blob != nil },
            sortBy: [SortDescriptor(\.byteSize)]
        )
        descriptor.fetchLimit = 5
        guard let items = try? context.fetch(descriptor) else { return nil }
        let blobs = items.compactMap(\.blob)
        guard !blobs.isEmpty else { return nil }
        return blobs.contains { $0.decryptedData() != nil }
    }

    private func finishBoot(container: ModelContainer, environment: (() -> StorageEnvironment)?) {
        let store = HistoryStore(container: container)
        store.setVisible(!historyLock.isLocked)
        historyStore = store
        var storageEnvironment = environment?() ?? .live(
            rules: ClipboardRules.fromUserDefaults(),
            remoteGIFFetcher: RemoteGIFFetcher.make(isHistoryLocked: { [weak self] in
                await MainActor.run { self?.isHistoryLockedNow() ?? true }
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
        startQuickInsert(container: container)
        startWidget(container: container)
        launchWork = Task(priority: .utility) {
            _ = LinkPreviewCache.shared
            await LaunchMigrator.run(LaunchMigration.standard(service: service))
            // A clip saved before it was judged, when Pesto was last stopped, is judged now, as the Mac does at launch.
            await service.resumePendingAnalysis()
            try? await service.ensureSnippetsCollection()
            await self.pruneHistory(force: true)
            #if DEBUG
            await MobileSeed.runIfAsked(state: self)
            #endif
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
