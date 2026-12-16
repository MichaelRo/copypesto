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
    /// This device shows a one-time pairing code (ADR 0121).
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
    /// The request carried a tag made with the code this device shows: one tap allows it, with no words (ADR 0121).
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

    public private(set) var status: SyncStatus = .off
    public internal(set) var flow: SyncFlow = .idle
    public internal(set) var isEnabled: Bool
    public private(set) var keepsHere = 0
    public internal(set) var pendingJoin: SyncPendingJoin?
    public private(set) var peerDeviceNames: [String: String] = [:]
    /// Devices in This Sync (ADR 0122): this device first, then every device it verified in this epoch.
    public private(set) var devices: [SyncDeviceEntry] = []
    /// Whether this sync group is on an earlier epoch/grant and ready for post-quantum key rotation (ADR 0123).
    public private(set) var postQuantumReadiness: SyncPostQuantumReadiness = .notApplicable
    /// The apps the other devices' clips came from, each time their catalogs are read (ADR 0068).
    @ObservationIgnored public var onAppCatalog: (@MainActor ([SyncAppCatalog.Entry]) -> Void)?

    var env: Environment
    private let baseDeviceID: String
    private(set) var service: SyncFolderService?
    var identity: SyncIdentity?
    var approverID: String?
    var expectedApproverKeys: SyncDevicePublicKeys?
    /// The pairing code this device shows, and when it began showing it; in memory only, never written (ADR 0121).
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
    private static func syncDeviceID(base: String, serial: Int) -> String {
        serial == 0 ? base : "\(base)-\(serial)"
    }

    // MARK: Turning on

    public func beginSetUp() {
        flow = .setUp
    }

    public func beginRecoveryKeyEntry() {
        flow = .enterRecoveryKey
    }

    public func cancelFlow() {
        cancelPairingCode()
        flow = .idle
        approverID = nil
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

    /// Looks at the folder: makes a new group when it is empty, offers to join one that is there, or says why the key
    /// is
    /// not available. Nothing is written for a group that exists until the person confirms.
    public func turnOn() async {
        do {
            let me = try loadIdentity()
            let layout = SyncFolderLayout(root: env.folder)
            switch try openGroup() {
            case .empty:
                let made = try SyncGroupManager.create(
                    layout: layout,
                    identity: me,
                    keyStore: env.keyStore,
                    now: env.now()
                )
                flow = .recoveryKey(made.recoveryKey)
                enable()
                await sendHistoryOfFirstDevice(me)
            case let .ready(group):
                let mine = (try? env.container.mainContext.fetchCount(FetchDescriptor<ClipboardItem>())) ?? 0
                let theirs = SyncGroupSurvey.clipCount(layout: layout, group: group, excluding: me.deviceID)
                flow = .joinOffer(thisMac: mine, group: theirs)
            case .needsKey:
                flow = env.keyStore.mode == .iCloudKeychain ? .iCloudKeychainOff : .needsKey
            }
        } catch {
            flow = .failed(Self.describe(error, device: env.deviceKind))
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

    private func enable() {
        guard let me = identity else { return }
        try? ensurePublishedIdentity(me, in: SyncFolderLayout(root: env.folder))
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
        created.start()
        refreshHeldCount()
    }

    /// Starts sync again at launch when it was on.
    public func resumeIfEnabled() {
        guard isEnabled, service == nil, (try? loadIdentity()) != nil else { return }
        enable()
    }

    public func syncNow() async {
        _ = await service?.syncNow()
        refresh()
    }

    // MARK: The key is not here

    public func useRecoveryKey(_ text: String) async {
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
        case .pairing, .waitingForApproval: collectGrant(layout)
        default: break
        }
        pendingJoin = isEnabled ? findJoinRequest(layout) : nil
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

    /// Turns sync off and leaves the group: this Mac's own files go from the folder and its marks are forgotten. The
    /// other Macs keep everything, and clips already on this Mac stay.
    public func leave() {
        cancelPairingCode()
        if let me = identity ?? (try? loadIdentity()) {
            if let message = removeThisMacFromFolder(me.deviceID) {
                flow = .failed(message)
                return
            }
        }
        service?.stop()
        service = nil
        peerDeviceNames = [:]
        devices = []
        postQuantumReadiness = .notApplicable
        SyncJournal.disable(for: env.container)
        env.highWater.save(SyncHighWater())
        pairingWords.removeAll()
        let serial: Int = env.defaults.value(for: Setting.syncDeviceSerial) + 1
        env.defaults.set(serial, for: Setting.syncDeviceSerial)
        env.deviceID = Self.syncDeviceID(base: baseDeviceID, serial: serial)
        identity = nil
        env.defaults.set(false, for: Setting.syncEnabled)
        isEnabled = false
        status = .off
        flow = .idle
    }

    /// Says in the folder that this Mac left (so the others take over its clips), then removes its folder. Returns what
    /// went wrong, in words, or nil.
    private func removeThisMacFromFolder(_ deviceID: String) -> String? {
        let layout = SyncFolderLayout(root: env.folder)
        let folder = layout.device(deviceID)
        do {
            let marker = layout.leftMarker(deviceID)
            try FileManager.default.createDirectory(
                at: marker.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            // Signed when this device still holds the key; an unsigned marker only lets others adopt its clips.
            var signature = Data()
            if let me = identity ?? (try? loadIdentity()), case let .ready(group) = try? openGroup() {
                signature = try SyncDeparture.signed(
                    vaultID: group.vault.vaultID, epoch: group.epoch, deviceID: deviceID, by: me.keys
                )
            }
            try SyncFolderService.defaultWriteData(signature, to: marker)
            if FileManager.default.fileExists(atPath: folder.path) { try FileManager.default.removeItem(at: folder) }
            return nil
        } catch {
            return SyncCopy.couldNotLeave(env.deviceKind) + error.localizedDescription
        }
    }

    /// Stops reading and writing while the app is away (an iPhone app in the background) without turning sync off:
    /// the journal keeps stamping, and `resumeIfEnabled` starts again from where it was.
    public func suspend() {
        cancelPairingCode()
        service?.stop()
        service = nil
        peerDeviceNames = [:]
        devices = []
        postQuantumReadiness = .notApplicable
    }

    public var deviceKind: SyncDeviceKind {
        env.deviceKind
    }

    /// Stops reading and writing now and leaves the folder alone.
    public func pause() {
        cancelPairingCode()
        service?.stop()
        service = nil
        peerDeviceNames = [:]
        devices = []
        postQuantumReadiness = .notApplicable
        SyncJournal.disable(for: env.container)
        env.defaults.set(false, for: Setting.syncEnabled)
        isEnabled = false
        status = .off
    }
}

extension SyncController {
    func openGroup() throws -> SyncGroupOpening {
        let joined = env.highWater.load().vaultFloor.flatMap { Data(hexString: $0.vaultID) }
        return try SyncGroupManager.open(
            layout: SyncFolderLayout(root: env.folder), keyStore: env.keyStore, preferring: joined
        )
    }

    private func refreshHeldCount() {
        let secrets = includesSecrets
        let context = ModelContext(env.container)
        let big = AutoBackupSettings.largestClipBytes
        let descriptor = secrets
            ?
            FetchDescriptor<ClipboardItem>(predicate: #Predicate {
                $0.sensitivityRaw == "credential" || $0.byteSize > big
            })
            : FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.sensitivityRaw != nil || $0.byteSize > big })
        keepsHere = (try? context.fetchCount(descriptor)) ?? 0
    }
}

extension SyncController {
    public func reset() async {
        cancelPairingCode()
        do {
            let me = try loadIdentity()
            let layout = SyncFolderLayout(root: env.folder)
            let next: (group: SyncGroup, recoveryKey: String)
            switch try openGroup() {
            case let .ready(group):
                next = try SyncGroupManager.reset(
                    layout: layout, from: group, identity: me, keyStore: env.keyStore, now: env.now()
                )
            case let .needsKey(vault):
                next = try SyncGroupManager.forceResetWithoutKey(
                    layout: layout, from: vault, identity: me, keyStore: env.keyStore, now: env.now()
                )
            case .empty:
                return
            }
            flow = .recoveryKey(next.recoveryKey)
            try? FileManager.default.removeItem(at: layout.joinRequest(me.deviceID))
            if !isEnabled || service == nil {
                enable()
            }
            await syncNow()
        } catch {
            flow = .failed(Self.describe(error, device: env.deviceKind))
        }
    }

    static func publicIdentities(_ layout: SyncFolderLayout) -> [SyncPublicIdentity] {
        layout.deviceIDs().compactMap { id in
            SyncSmallFile.read(layout.identity(id)).flatMap { try? SyncPublicIdentity.parse($0) }
        }
    }

    static func describe(_ error: any Error, device: SyncDeviceKind = .mac) -> String {
        switch error {
        case SyncKeyStoreError.entitlementMissing: "This build cannot use iCloud Keychain. Use a recovery key instead."
        case SyncKeyStoreError.locked: SyncCopy.keychainLocked(device)
        case SyncKeyStoreError.conflict: "A different key is already stored for this sync."
        default: "Sync could not continue: \(error.localizedDescription)"
        }
    }
}
