// SPDX-License-Identifier: MIT
import Foundation
import Observation
import os
import SwiftData

private let logger = Logger(subsystem: AppIdentity.logSubsystem, category: "SyncController")

/// What Settings shows while sync is being turned on, joined or paired. Each case is one screen of the design.
public enum SyncFlow: Equatable, Sendable {
    case idle
    case setUp
    case joinOffer(thisMac: Int, group: Int)
    case iCloudKeychainOff
    case needsKey
    case pairing(words: [String], approver: String)
    case enterRecoveryKey
    case recoveryKey(String)
    case failed(String)
    /// This device shows a one-time pairing code (ADR 0017).
    case showingCode(payload: String, expiresAt: Date)
    case codeExpired
    /// Two devices sent a request under one code, so neither was allowed and the code ended.
    case codeScannedTwice
    /// This device scanned a valid code and waits for the other device's folder file to arrive over iCloud Drive.
    case waitingForPeer(role: SyncPairingRole)
    /// This device scanned an approver's code and waits for its grant.
    case waitingForApproval(name: String)
    /// This device scanned the code of a device that needs the key; one tap allows it.
    case allowScanned(name: String, nameInUse: Bool)
}

public struct SyncPendingJoin: Equatable, Sendable {
    public let request: SyncJoinRequest
    public let words: [String]
    /// The request carried a tag made with the code this device shows: one tap allows it, with no words (ADR 0017).
    public let byCode: Bool
    /// Another device in the sync already has this name.
    public let nameInUse: Bool

    public var name: String {
        SyncDeviceName.shown(request.name)
    }

    public init(request: SyncJoinRequest, words: [String], byCode: Bool = false, nameInUse: Bool = false) {
        self.request = request
        self.words = words
        self.byCode = byCode
        self.nameInUse = nameInUse
    }
}

public enum SyncFailureAction: Equatable, Sendable {
    case turnOn
    case reset
    case none
}

/// Everything the Settings UI asks of sync, in one place that can be tested without a window: turning it on, joining
/// a group, asking another Mac for the key, allowing a Mac, Reset Sync and Leave Sync. It owns the folder service while
/// sync is on. The UI only reads its state and calls these.
@MainActor
@Observable
public final class SyncController {
    public struct Environment {
        public var container: ModelContainer
        public var storage: StorageService
        public var folder: URL
        public var keyStore: any SyncKeyStoring
        public var deviceKeys: any SyncDeviceKeyStoring
        public var highWater: any SyncHighWaterStoring
        public var defaults: UserDefaults
        public var deviceID: String
        public var deviceName: String
        public var deviceKind: SyncDeviceKind = .mac
        public var isLocked: @MainActor () -> Bool = { false }
        public var now: @Sendable () -> Date = { .now }
        public var timing = SyncFolderService.Timing()

        public init(
            container: ModelContainer, storage: StorageService, folder: URL, keyStore: any SyncKeyStoring,
            deviceKeys: any SyncDeviceKeyStoring, highWater: any SyncHighWaterStoring, defaults: UserDefaults,
            deviceID: String, deviceName: String
        ) {
            self.container = container
            self.storage = storage
            self.folder = folder
            self.keyStore = keyStore
            self.deviceKeys = deviceKeys
            self.highWater = highWater
            self.defaults = defaults
            self.deviceID = deviceID
            self.deviceName = deviceName
        }
    }

    public internal(set) var status: SyncStatus = .off
    public internal(set) var flow: SyncFlow = .idle
    public internal(set) var isEnabled: Bool
    public internal(set) var isTurningOn = false
    public internal(set) var isResetting = false
    public internal(set) var isSurveyingGroup = false
    public internal(set) var lastFailureRetryAction: SyncFailureAction = .turnOn
    public internal(set) var lastFailureCanReset = false
    public internal(set) var keepsHere = 0
    public internal(set) var pendingJoin: SyncPendingJoin?
    public internal(set) var peerDeviceNames: [String: String] = [:]
    /// Devices in This Sync (ADR 0017): this device first, then every device it verified in this epoch.
    public internal(set) var devices: [SyncDeviceEntry] = []
    /// Whether this sync group is on an earlier epoch/grant and ready for post-quantum key rotation (ADR 0018).
    public internal(set) var postQuantumReadiness: SyncPostQuantumReadiness = .notApplicable
    /// The apps the other devices' clips came from, each time their catalogs are read (ADR 0017).
    @ObservationIgnored public var onAppCatalog: (@MainActor ([SyncAppCatalog.Entry]) -> Void)?

    var env: Environment
    var turnOnGeneration = 0
    @ObservationIgnored var inFlightWork: Task<Void, Never>?
    let baseDeviceID: String
    var service: SyncFolderService?
    var identity: SyncIdentity?
    var approverID: String?
    var expectedApproverKeys: SyncDevicePublicKeys?
    /// The pairing code this device shows, and when it began showing it; in memory only, never written (ADR 0017).
    @ObservationIgnored var shownOffer: SyncPairingOffer?
    @ObservationIgnored var shownOfferStartedAt: Date?
    /// The code a joiner already used, kept until it expires so a second device that scanned it is noticed.
    @ObservationIgnored var consumedOffer: (offer: SyncPairingOffer, joinerID: String)?
    /// The code this device scanned, and for Flow B the request it pinned.
    @ObservationIgnored var scannedOffer: SyncPairingOffer?
    @ObservationIgnored var scannedRequest: SyncJoinRequest?
    @ObservationIgnored var scannedAt: Date?
    /// A valid scanned offer whose peer folder file has not arrived yet (polled by `refreshPairingCode`).
    @ObservationIgnored var pendingScannedOffer: SyncPairingOffer?
    @ObservationIgnored var pendingScanStartedAt: Date?
    /// A join request is shown to the approving Mac for this long. Someone who plants requests cannot wear the person
    /// down at the prompt forever, and an old one is not an answer to anyone who is waiting.
    public static let joinRequestLifetime: TimeInterval = 24 * 3600
    /// How far ahead of this Mac's clock a request may be dated. The date is the requester's own claim, so one dated
    /// in the future would otherwise never expire.
    public static let joinRequestClockSkew: TimeInterval = 10 * 60

    var ignored: Set<String> = []
    /// The words of a request, kept because deriving them is deliberately slow and a refresh asks again and again.
    var pairingWords: [String: [String]] = [:]

    /// "Pesto \u{203A} Pesto Sync": the last two parts of the folder, how a person would say where it is.
    public var folderDisplayName: String {
        [env.folder.deletingLastPathComponent().lastPathComponent, env.folder.lastPathComponent]
            .joined(separator: " \u{203A} ")
    }

    public var keyMode: SyncKeyMode {
        env.keyStore.mode
    }

    public var folderURL: URL {
        env.folder
    }

    #if os(macOS)
    public var isWatchingFolder: Bool {
        service?.isWatchingFolder == true
    }
    #endif

    public var includesSecrets: Bool {
        env.defaults.value(for: Setting.syncIncludesSecrets)
    }

    public init(_ environment: Environment) {
        env = environment
        baseDeviceID = environment.deviceID
        isEnabled = environment.defaults.value(for: Setting.syncEnabled)
        env.deviceID = Self.syncDeviceID(
            base: baseDeviceID,
            serial: environment.defaults.value(for: Setting.syncDeviceSerial)
        )
    }

    /// A Mac that leaves and joins again is a new device to the others: the log it wrote before is gone, and its new
    /// sequence numbers would otherwise fall below the marks they hold for the old one.
    static func syncDeviceID(base: String, serial: Int) -> String {
        serial == 0 ? base : "\(base)-\(serial)"
    }

    // MARK: Turning on

    public func beginSetUp() {
        flow = .setUp
    }

    public func beginRecoveryKeyEntry() {
        flow = .enterRecoveryKey
    }

    func cancelInFlightTurnOn() {
        turnOnGeneration &+= 1
        inFlightWork?.cancel()
        inFlightWork = nil
        isTurningOn = false
        isSurveyingGroup = false
    }

    public func cancelFlow() {
        cancelInFlightTurnOn()
        cancelPairingCode()
        flow = .idle
        approverID = nil
    }

    public func retryLastFailure() async {
        switch lastFailureRetryAction {
        case .turnOn: await turnOn()
        case .reset: await reset()
        case .none: cancelFlow()
        }
    }

    public func chooseFolder(_ url: URL) {
        env.folder = url
        env.defaults.set(url.path, for: Setting.syncFolderPath)
    }

    /// Moves this Mac to another folder: sync stops here, the old folder is left exactly as it is, and the set-up sheet
    /// opens for the new one (a new group there, or an offer to join the one that is).
    public func changeFolder(to url: URL) {
        pause()
        env.highWater.save(SyncHighWater())
        pairingWords.removeAll()
        chooseFolder(url)
        flow = .setUp
    }

    /// Looks at the folder off the main actor: makes a new group when it is empty, transitions immediately to the join
    /// offer while synced clip counts load in the background, or says why the key is not available. Nothing is written
    /// for a group that exists until the person confirms.
    public func turnOn() async {
        guard !isTurningOn, !isResetting, !refusesWhileLocked() else { return }
        cancelInFlightTurnOn()
        let generation = turnOnGeneration
        isTurningOn = true
        defer {
            if generation == turnOnGeneration { isTurningOn = false }
        }
        do {
            let me = try loadIdentity()
            let folder = env.folder
            let keyStore = env.keyStore
            let joined = env.highWater.load().vaultFloor.flatMap { Data(hexString: $0.vaultID) }
            let openTask = Task.detached(priority: .userInitiated) {
                try SyncGroupManager.open(
                    layout: SyncFolderLayout(root: folder), keyStore: keyStore, preferring: joined
                )
            }
            inFlightWork = Task { _ = try? await openTask.value }
            let opening = try await openTask.value
            guard generation == turnOnGeneration, !Task.isCancelled, !refusesWhileLocked() else { return }
            try await completeTurnOn(
                opening: opening, me: me, layout: SyncFolderLayout(root: folder),
                keyStore: keyStore, generation: generation
            )
        } catch is CancellationError {
            return
        } catch {
            guard generation == turnOnGeneration else { return }
            inFlightWork = nil
            isSurveyingGroup = false
            lastFailureRetryAction = .turnOn
            lastFailureCanReset = !SyncFolderLayout(root: env.folder).vaultFiles().isEmpty
            flow = .failed(Self.describe(error, device: env.deviceKind))
        }
    }

    private func completeTurnOn(
        opening: SyncGroupOpening, me: SyncIdentity, layout: SyncFolderLayout,
        keyStore: any SyncKeyStoring, generation: Int
    ) async throws {
        switch opening {
        case .empty:
            let now = env.now()
            let createTask = Task.detached(priority: .userInitiated) {
                try Task.checkCancellation()
                return try SyncGroupManager.create(layout: layout, identity: me, keyStore: keyStore, now: now)
            }
            inFlightWork = Task { _ = try? await createTask.value }
            let made = try await createTask.value
            guard generation == turnOnGeneration, !Task.isCancelled else { return }
            inFlightWork = nil
            isTurningOn = false
            showNewRecoveryKey(made.recoveryKey)
            enable()
            await sendHistoryOfFirstDevice(me)
        case let .ready(group):
            let mine = (try? env.container.mainContext.fetchCount(FetchDescriptor<ClipboardItem>())) ?? 0
            inFlightWork = nil
            isTurningOn = false
            isSurveyingGroup = true
            flow = .joinOffer(thisMac: mine, group: 0)
            let myDeviceID = me.deviceID
            let theirs = await Task.detached(priority: .userInitiated) {
                SyncGroupSurvey.clipCount(layout: layout, group: group, excluding: myDeviceID)
            }.value
            guard generation == turnOnGeneration, !Task.isCancelled else { return }
            isSurveyingGroup = false
            if case .joinOffer = flow {
                flow = .joinOffer(thisMac: mine, group: theirs)
            }
        case .needsKey:
            inFlightWork = nil
            flow = env.keyStore.mode == .iCloudKeychain ? .iCloudKeychainOff : .needsKey
        }
    }

    /// Making the group announced this device, so its first pass does not send the history again; what was copied
    /// before sync was on carries no stamp and would otherwise never leave this device.
    private func sendHistoryOfFirstDevice(_ me: SyncIdentity) async {
        do {
            try await env.storage.restampForSync(.notFrom(deviceID: me.deviceID))
        } catch {
            logger.error("The history could not be marked for sync: \(error.localizedDescription, privacy: .public)")
        }
        await syncNow()
    }

    public func confirmJoin() {
        guard !refusesWhileLocked() else { return }
        cancelInFlightTurnOn()
        if let me = identity ?? (try? loadIdentity()) {
            try? FileManager.default.removeItem(at: SyncFolderLayout(root: env.folder).joinRequest(me.deviceID))
        }
        flow = .idle
        enable()
    }

    func loadIdentity() throws -> SyncIdentity {
        if let identity { return identity }
        let keys: SyncDeviceKeys
        if let stored = try env.deviceKeys.deviceKeys() {
            if PostQuantumSupport.isAvailable, !stored.hasPostQuantumSigning || !stored.hasPostQuantumAgreement,
               #available(macOS 26.0, iOS 26.0, *),
               let pqSigning = try? MLDSA65PrivateKeyBox(),
               let pqAgreement = try? XWingPrivateKeyBox()
            {
                let upgraded = SyncDeviceKeys(
                    signing: stored.signing,
                    agreement: stored.agreement,
                    pqSigning: stored.pqSigning ?? pqSigning,
                    pqAgreement: stored.pqAgreement ?? pqAgreement
                )
                try env.deviceKeys.saveDeviceKeys(upgraded)
                keys = (try? env.deviceKeys.deviceKeys()) ?? upgraded
            } else {
                keys = stored
            }
        } else {
            keys = .generate()
            try env.deviceKeys.saveDeviceKeys(keys)
        }
        let me = SyncIdentity(deviceID: env.deviceID, name: env.deviceName, keys: keys)
        identity = me
        return me
    }

    func enable(prepareFolderSynchronously: Bool = true) {
        guard let me = identity else { return }
        if prepareFolderSynchronously {
            try? ensurePublishedIdentity(me, in: SyncFolderLayout(root: env.folder))
        }
        env.defaults.set(true, for: Setting.syncEnabled)
        isEnabled = true
        SyncJournal.enable(
            for: env.container,
            clock: SyncClock(deviceID: me.deviceID, defaults: env.defaults, now: env.now)
        )
        let defaults = env.defaults
        let created = SyncFolderService(
            container: env.container, storage: env.storage, layout: SyncFolderLayout(root: env.folder), identity: me,
            keyStore: env.keyStore, highWater: env.highWater, timing: env.timing,
            includeSensitive: { defaults.value(for: Setting.syncIncludesSecrets) }, isLocked: env.isLocked,
            now: env.now,
            deviceKind: env.deviceKind
        )
        created.onStatusChange = { [weak self] new in self?.status = new }
        created.onAppCatalog = { [weak self] entries in self?.onAppCatalog?(entries) }
        created.onDevicesChange = { [weak self] entries in
            guard let self, devices != entries else { return }
            devices = entries
        }
        created.onPeerDevicesChange = { [weak self] names in
            guard let self, peerDeviceNames != names else { return }
            peerDeviceNames = names
        }
        created.onPostQuantumReadinessChange = { [weak self] readiness in
            guard let self, postQuantumReadiness != readiness else { return }
            postQuantumReadiness = readiness
        }
        service?.stop()
        service = created
        created.start(createRootDirectory: prepareFolderSynchronously)
        refreshHeldCount()
    }

    public func syncNow() async {
        _ = await service?.syncNow()
        refresh()
    }

    // MARK: The key is not here

    public func useRecoveryKey(_ text: String) async {
        guard !refusesWhileLocked() else { return }
        do {
            let key = try SyncKey(recoveryKey: text)
            guard case let .needsKey(vault) = try openGroup() else {
                flow = .failed("There is no Pesto sync in this folder.")
                return
            }
            guard vault.accepts(key) else {
                flow = .failed("That recovery key does not open the sync in this folder. Check it for a typo.")
                return
            }
            try env.keyStore.saveSyncKey(key, vaultID: vault.vaultID, epoch: vault.epoch)
            if let me = identity ?? (try? loadIdentity()) {
                try? FileManager.default.removeItem(at: SyncFolderLayout(root: env.folder).joinRequest(me.deviceID))
            }
            if isEnabled {
                flow = .idle
                Task { await syncNow() }
            } else {
                await turnOn()
            }
        } catch {
            flow = .failed(Self.describe(error, device: env.deviceKind))
        }
    }

    public func askAnotherMac() {
        do {
            let me = try loadIdentity()
            let layout = SyncFolderLayout(root: env.folder)
            guard case let .needsKey(vault) = try openGroup() else { return }
            guard let approver = Self.publicIdentities(layout).first(where: { $0.deviceID != me.deviceID }) else {
                flow = .failed(SyncCopy.noOtherDevice(env.deviceKind))
                return
            }
            let request = try SyncJoinRequest(
                deviceID: me.deviceID, name: me.name, keys: me.keys.publicKeys, vaultID: vault.vaultID,
                approverKeyID: approver.keys.keyID, createdAt: env.now()
            ).signed(by: me.keys)
            try FileManager.default.createDirectory(at: layout.device(me.deviceID), withIntermediateDirectories: true)
            try SyncFolderService.defaultWriteData(request.serialized(), to: layout.joinRequest(me.deviceID))
            approverID = approver.deviceID
            expectedApproverKeys = approver.keys
            flow = .pairing(words: request.pairingWords(approver: approver.keys), approver: approver.name)
        } catch {
            flow = .failed(Self.describe(error, device: env.deviceKind))
        }
    }

    // MARK: Looking for requests and grants (called by a timer while Settings is open)

    public func refresh() {
        refreshHeldCount()
        let layout = SyncFolderLayout(root: env.folder)
        refreshPairingCode(layout)
        switch flow {
        case .pairing, .waitingForApproval: if !env.isLocked() { collectGrant(layout) }
        default: break
        }
        pendingJoin = isEnabled && !env.isLocked() ? findJoinRequest(layout) : nil
    }

    private func collectGrant(_ layout: SyncFolderLayout) {
        guard let me = identity, let approverID else { return }
        let url = layout.grants(approverID).appendingPathComponent("\(me.deviceID).pestogrant")
        guard let data = SyncSmallFile.read(url), let grant = try? SyncGrant.parse(data),
              let approver = Self.publicIdentities(layout).first(where: { $0.deviceID == approverID }),
              expectedApproverKeys.map({ approver.keys == $0 }) ?? true,
              scannedOffer.map({ SyncPairingTag.fingerprint(of: approver.keys, matches: $0.fingerprint) }) ?? true,
              case let .needsKey(vault) = try? openGroup() else { return }
        do {
            let opened = try grant.open(
                device: me.keys, deviceID: me.deviceID, vaultID: vault.vaultID, expectedApprover: approver.keys
            )
            guard vault.accepts(opened.key) else { throw SyncError.wrongKey }
            try env.keyStore.saveSyncKey(opened.key, vaultID: vault.vaultID, epoch: opened.epoch)
            try? FileManager.default.removeItem(at: layout.joinRequest(me.deviceID))
            self.approverID = nil
            expectedApproverKeys = nil
            scannedOffer = nil
            if isEnabled {
                flow = .idle
                Task { await syncNow() }
            } else {
                Task { await turnOn() }
            }
        } catch {
            flow = .failed(SyncCopy.grantDidNotOpen(env.deviceKind))
        }
    }

    static func isFresh(_ request: SyncJoinRequest, now: Date) -> Bool {
        let age = now.timeIntervalSince(request.createdAt)
        return age <= joinRequestLifetime && age >= -joinRequestClockSkew
    }

    // MARK: Settings

    public func setIncludesSecrets(_ on: Bool) async {
        env.defaults.set(on, for: Setting.syncIncludesSecrets)
        // What may leave this Mac changed: write everything that now may, or withdraw what no longer may.
        _ = try? await env.storage.restampForSync(.sensitive)
        refreshHeldCount()
        await syncNow()
    }

    public func showRecoveryKey() -> String? {
        guard case let .ready(group) = try? openGroup() else { return nil }
        return group.key.recoveryKey
    }

    /// Shows the recovery key again (the caller has asked for fresh authentication first).
    public func presentRecoveryKey() {
        if let key = showRecoveryKey() { flow = .recoveryKey(key) }
    }

    public var deviceKind: SyncDeviceKind {
        env.deviceKind
    }
}
