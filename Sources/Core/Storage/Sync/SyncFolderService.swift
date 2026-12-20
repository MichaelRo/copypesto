// SPDX-License-Identifier: MIT
import Foundation
import os
import SwiftData

private let logger = Logger(subsystem: AppIdentity.logSubsystem, category: "SyncFolderService")

/// Keeps this Mac's log and the other Macs' logs in step through the sync folder (ADR 0017). It writes what changed
/// here
/// (a batch window after a save), reads what the others wrote (a folder watcher, with a poll as a fallback), applies it
/// through `StorageService.applySync`, and always has a real state to show. A paste, a capture and the shelf never wait
/// for it. Nothing here uses the network: the folder's own provider (iCloud Drive) is the only transport.
@MainActor
public final class SyncFolderService {
    public struct Timing: Sendable {
        public var batchWindow: Duration = .seconds(1)
        public var pollInterval: Duration = .seconds(30)
        public var quietAfter: TimeInterval = 6 * 3600
        public var compactAfterSegments = 100
        public var batchesPerPass = 20

        public init() {}
    }

    private let container: ModelContainer
    let storage: StorageService
    let layout: SyncFolderLayout
    let identity: SyncIdentity
    private let keyStore: any SyncKeyStoring
    private let highWaterStore: any SyncHighWaterStoring
    let includeSensitive: @MainActor () -> Bool
    private let isLocked: @MainActor () -> Bool
    let isReadable: @Sendable (URL) -> Bool
    let folderProbe: FolderProbe
    let now: @Sendable () -> Date
    let timing: Timing
    let deviceKind: SyncDeviceKind

    public private(set) var status: SyncStatus = .off
    public var onStatusChange: (@MainActor (SyncStatus) -> Void)?
    public var onPeerDevicesChange: (@MainActor ([String: String]) -> Void)?
    /// Devices in This Sync (ADR 0017), after each pass; empty when stopped or locked.
    public var onDevicesChange: (@MainActor ([SyncDeviceEntry]) -> Void)?
    /// Whether this sync group is on an earlier epoch/grant and ready for post-quantum key rotation (ADR 0018).
    public var onPostQuantumReadinessChange: (@MainActor (SyncPostQuantumReadiness) -> Void)?
    /// The apps another device's clips came from (ADR 0017), each time a catalog is read.
    public var onAppCatalog: (@MainActor ([SyncAppCatalog.Entry]) -> Void)?

    private var group: SyncGroup?
    var water: SyncHighWater
    private var savedWater: SyncHighWater
    private var stopped = false
    var isStopped: Bool {
        stopped
    }

    var ownLast: (sequence: UInt64, hash: String) = (0, SyncManifest.zeroHash)
    private var ownLogRecovered = false
    private var lastReceived: Date?
    private var current: Task<Void, Never>?
    var segmentsAfterCompaction = 0
    private var again = false
    private var pending: Task<Void, Never>?
    private var loop: Task<Void, Never>?
    private var observer: (any NSObjectProtocol)?
    private var watcher: SyncFolderWatcher?
    /// What this device last wrote to its app catalog in this run, so an unchanged list is not written again, and the
    /// last sequence it was checked at: an idle pass (nothing new written) does not look at the history again.
    var writtenCatalog: [SyncAppCatalog.Entry]?
    var catalogCheckedAt: UInt64?
    /// The epoch the catalog was sealed under: after Reset Sync the same list is written again, or peers refuse it.
    var catalogEpoch: UInt32?
    /// When each other device's catalog file last changed, so an idle pass reads none of them again.
    var readCatalogDates: [String: Date] = [:]

    public init(
        container: ModelContainer, storage: StorageService, layout: SyncFolderLayout, identity: SyncIdentity,
        keyStore: any SyncKeyStoring, highWater: any SyncHighWaterStoring, timing: Timing = Timing(),
        includeSensitive: @escaping @MainActor () -> Bool = { false },
        isLocked: @escaping @MainActor () -> Bool = { false },
        isReadable: (@Sendable (URL) -> Bool)? = nil,
        folderProbe: FolderProbe = FolderProbe(),
        now: @escaping @Sendable () -> Date = { .now },
        deviceKind: SyncDeviceKind = .mac
    ) {
        self.deviceKind = deviceKind
        self.container = container
        self.storage = storage
        self.layout = layout
        self.identity = identity
        self.keyStore = keyStore
        highWaterStore = highWater
        water = highWater.load()
        savedWater = water
        self.timing = timing
        self.includeSensitive = includeSensitive
        self.isLocked = isLocked
        self.isReadable = isReadable ?? { SyncFileAvailability.isReadable($0) }
        self.folderProbe = folderProbe
        self.now = now
    }

    // MARK: Running

    #if os(macOS)
    var isWatchingFolder: Bool {
        watcher?.isWatching == true
    }
    #endif

    public func start() {
        guard loop == nil else { return }
        stopped = false
        observer = ModelSaveObserver.observeChanges(in: container) { [weak self] _ in self?.scheduleSoon() }
        watcher = SyncFolderWatcher(url: layout.root) { [weak self] in
            Task { @MainActor in self?.scheduleSoon() }
        }
        try? FileManager.default.createDirectory(at: layout.root, withIntermediateDirectories: true)
        watcher?.start()
        loop = Task { [weak self] in
            while !Task.isCancelled {
                await self?.syncNow()
                try? await Task.sleep(for: self?.timing.pollInterval ?? .seconds(30))
            }
        }
    }

    /// Also ends a pass that is running: an iPhone stops when its folder's security scope is about to end.
    public func stop() {
        stopped = true
        current?.cancel()
        loop?.cancel()
        pending?.cancel()
        loop = nil
        pending = nil
        watcher?.stop()
        watcher = nil
        if let observer { NotificationCenter.default.removeObserver(observer) }
        observer = nil
        group = nil
        onPeerDevicesChange?([:])
        onDevicesChange?([])
        onPostQuantumReadinessChange?(.notApplicable)
        set(.off)
    }

    /// A pass that was in flight when the person left sync or changed the folder must not write its marks back over
    /// the fresh ones the controller saved, and an unchanged mark is not written again.
    func saveWater() {
        guard !stopped, water != savedWater else { return }
        highWaterStore.save(water)
        savedWater = water
    }

    func scheduleSoon() {
        guard !stopped else { return }
        pending?.cancel()
        pending = Task { [weak self] in
            try? await Task.sleep(for: self?.timing.batchWindow ?? .seconds(1))
            guard !Task.isCancelled, let self, !self.stopped else { return }
            await self.syncNow()
        }
    }

    func set(_ new: SyncStatus) {
        guard status != new else { return }
        status = new
        onStatusChange?(new)
    }

    // MARK: One pass

    /// Writes what is waiting, then reads what arrived. Returns the state it ended in.
    @discardableResult
    public func syncNow() async -> SyncStatus {
        guard !stopped else { return status }
        if let current {
            // A pass is running: ask for one more after it, and wait for the whole run so the caller sees its result.
            again = true
            await current.value
            return status
        }
        // The run clears `current` itself, in the same main-actor step as its last check of `again`. Cleared by this
        // caller after `await`, a sync asked for in between would join a run that had already ended and never pass.
        let run = Task { @MainActor in
            repeat {
                again = false
                await pass()
            } while again && !stopped && !Task.isCancelled
            current = nil
        }
        current = run
        await run.value
        return status
    }

    private func pass() async {
        if isLocked() {
            onPeerDevicesChange?([:])
            onDevicesChange?([])
            return set(.paused)
        }
        guard await Self.rootExists(at: layout.root.path) else {
            onDevicesChange?([])
            return set(.folderMissing)
        }
        // Only a pass that opened the group lists it: a stale one would show devices a Reset Sync removed.
        let reached = await exchange()
        guard !stopped, !Task.isCancelled, !isLocked() else { return }
        if let reached {
            await listDevices(reached)
        } else {
            onDevicesChange?([])
        }
    }

    /// One exchange with the folder. Returns the group it opened, also when a later step failed.
    private func exchange() async -> SyncGroup? {
        var reached: SyncGroup?
        do {
            try Task.checkCancellation()
            guard let opened = try await openGroup() else { return nil }
            try await switchEpochIfNeeded(opened.group, epochAdvanced: opened.epochAdvanced)
            let current = group ?? opened.group
            reached = current
            try await adoptClipsOfMacsThatLeft(current)
            guard try await recoverOwnLogIfNeeded(current) else {
                set(.waitingForFolder)
                return reached
            }
            try Task.checkCancellation()
            try await write(current)
            try Task.checkCancellation()
            await writeAppCatalogIfChanged(current)
            try await compactIfNeeded(current)
            try Task.checkCancellation()
            try await read(current)
        } catch is CancellationError {
            return nil
        } catch let error as SyncError {
            set(.refused(SyncCopy.refusal(error, device: deviceKind)))
        } catch {
            if Self.isStorageFullError(error) {
                set(.storageFull(isICloud: folderProbe.isICloud(layout.root)))
            } else {
                set(.refused("Sync stopped: \(error.localizedDescription)"))
            }
        }
        return reached
    }

    private func openGroup() async throws -> (group: SyncGroup, epochAdvanced: Bool)? {
        let joined = water.vaultFloor.flatMap { Data(hexString: $0.vaultID) }
        switch try await Self.openGroupOffMain(layout: layout, keyStore: keyStore, preferring: joined) {
        case .empty:
            set(.waitingForFolder)
            onPostQuantumReadinessChange?(.notApplicable)
            return nil
        case let .needsKey(vault):
            try water.check(vaultID: vault.vaultID, epoch: vault.epoch)
            set(.needsKey)
            onPostQuantumReadinessChange?(.notApplicable)
            return nil
        case let .ready(found):
            let priorEpoch = water.vaultFloor?.epoch
            try water.admit(vaultID: found.vault.vaultID, epoch: found.epoch)
            saveWater()
            let epochAdvanced = priorEpoch.map { $0 != found.epoch } ?? false
            return (found, epochAdvanced)
        }
    }

    /// The first time this Mac sees the group, and again after a new epoch (Reset Sync on another Mac): announce this
    /// Mac
    /// under the key, and write the whole history under it, because the others read only what is written under their
    /// key. A Mac that is already announced writes nothing again, so a restart never re-stamps (and so never overrides)
    /// an edit another Mac made meanwhile.
    private func switchEpochIfNeeded(_ found: SyncGroup, epochAdvanced: Bool) async throws {
        let ownRecord = found.devices.first { $0.deviceID == identity.deviceID }
        let announced = ownRecord != nil
        let hasStaleMarks = water.marks.values.contains { $0.epoch != found.epoch }
        let epochChanged = epochAdvanced || hasStaleMarks || (group.map { $0.epoch != found.epoch } ?? false)
        let needsRestamp = !announced || epochChanged || water.pendingRestamp == true
        if announced, !epochChanged, !needsRestamp {
            if let ownRecord, ownRecord.keys != identity.keys.publicKeys {
                // Device upgraded from OS 15/18 to OS 26+: re-publish PQ public keys without re-stamping history.
                try SyncGroupManager.writeDeviceRecord(
                    layout: layout, vault: found.vault, key: found.key, identity: identity, now: now()
                )
                group = try await reloadGroupOffMain(preferring: found.vault.vaultID) ?? found
            } else {
                group = found
            }
            publishPeerDevices(group ?? found)
            await sendUnstampedOnce()
            return
        }
        water.pendingRestamp = true
        if epochChanged {
            try? FileManager.default.removeItem(at: layout.grants(identity.deviceID))
            water.resetMarks()
            ownLogRecovered = false
        }
        saveWater()
        if !announced || epochChanged || ownRecord?.keys != identity.keys.publicKeys {
            try SyncGroupManager.writeDeviceRecord(
                layout: layout, vault: found.vault, key: found.key, identity: identity, now: now()
            )
        }
        _ = try await storage.restampForSync(.notFrom(deviceID: identity.deviceID))
        water.pendingRestamp = false
        water.sentUnstampedHistory = true
        saveWater()
        let updated = try await reloadGroupOffMain(preferring: found.vault.vaultID) ?? found
        group = updated
        publishPeerDevices(updated)
    }

    var pinnedKeys: [String: SyncDevicePublicKeys] {
        (water.pins ?? [:]).compactMapValues(\.keys)
    }

    private func publishPeerDevices(_ current: SyncGroup) {
        let names: [String: String] = Dictionary(
            current.devices.compactMap { record in
                guard record.deviceID != identity.deviceID else { return nil }
                let trimmed = record.name.trimmingCharacters(in: .whitespacesAndNewlines)
                return trimmed.isEmpty ? nil : (record.deviceID, trimmed)
            },
            uniquingKeysWith: { _, latest in latest }
        )
        onPeerDevicesChange?(names)

        let capturedLayout = layout
        let capturedEpoch = current.epoch
        Task.detached(priority: .utility) { [weak self] in
            let readiness = SyncPostQuantumReadiness.evaluate(group: current, layout: capturedLayout)
            await MainActor.run {
                guard let self, !self.stopped, self.group?.epoch == capturedEpoch else { return }
                self.onPostQuantumReadinessChange?(readiness)
            }
        }
    }

    /// A device announced before turn-on stamped its history (ADR 0017) never sent what it held from before. Once per
    /// store (the high-water record remembers it), whatever still carries no stamp goes out. Only once: a clip copied
    /// later during Pause Sync stays on this device. A failure is logged and tried again on the next pass; it never
    /// stops the exchange.
    private func sendUnstampedOnce() async {
        guard water.sentUnstampedHistory != true else { return }
        do {
            let stamped = try await storage.restampForSync(.unstamped)
            water.sentUnstampedHistory = true
            saveWater()
            if stamped >
                0 { logger.info("Sent \(stamped, privacy: .public) clips and collections that were never sent") }
        } catch {
            logger.error("The unsent history could not be marked: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: Writing

    /// Finds where this Mac's own log ends, so the next segment chains from it. Returns false while the last file
    /// cannot be read yet (iCloud has it as a placeholder): writing now would chain from nothing and every other Mac
    /// would refuse the log. A file that is damaged is a refusal; one from an older epoch starts the new chain.
    private func recoverOwnLogIfNeeded(_ found: SyncGroup) async throws -> Bool {
        guard !ownLogRecovered else { return true }
        guard let recovered = try await Self.recoverOwnLogOffMain(
            layout: layout, deviceID: identity.deviceID, found: found, isReadable: isReadable
        ) else { return false }
        if let last = recovered { ownLast = last }
        ownLogRecovered = true
        return true
    }

    nonisolated static func sequenceRange(of name: String) -> (first: UInt64, last: UInt64)? {
        let parts = name.replacingOccurrences(of: ".pestolog", with: "").split(separator: "-")
        guard parts.count == 2, let first = UInt64(parts[0]), let last = UInt64(parts[1]) else { return nil }
        return (first, last)
    }

    func write(_ found: SyncGroup, snapshot: Bool = false) async throws {
        var wrote = false
        var drained = snapshot
        for _ in 0..<(snapshot ? Int.max : timing.batchesPerPass) {
            try Task.checkCancellation()
            let outbox = try await storage.buildOutbox(
                includeSensitive: includeSensitive(), syncKey: found.key, limit: snapshot ? 500 : 200
            )
            guard !outbox.records.isEmpty else {
                if !outbox.settled.isEmpty { try await storage.commitOutbox(outbox) }
                drained = true
                break
            }
            let writeContext = WriteContext(
                found: found, layout: layout, identity: identity, folderProbe: folderProbe, now: now
            )
            ownLast = try await Self.writeSegmentOffMain(
                outbox: outbox,
                context: writeContext,
                ownLast: ownLast,
                snapshot: snapshot
            )
            try await storage.commitOutbox(outbox)
            wrote = true
        }
        if wrote {
            let writeContext = WriteContext(
                found: found, layout: layout, identity: identity, folderProbe: folderProbe, now: now
            )
            try await Self.writeHeadOffMain(
                context: writeContext,
                ownLast: ownLast,
                cursors: water.marks.mapValues(\.sequence)
            )
        }
        if !drained { again = true }
    }

    func writeBlobs(_ blobs: [String: Data], _ found: SyncGroup) throws {
        try Self.writeBlobsOffMain(
            blobs, found, layout: layout, deviceID: identity.deviceID, folderProbe: folderProbe
        )
    }

    func writeHead(_ found: SyncGroup) throws {
        let head = SyncHead(
            deviceID: identity.deviceID, epoch: found.epoch, lastSequence: ownLast.sequence,
            lastManifestHash: ownLast.hash, cursors: water.marks.mapValues(\.sequence), writtenAt: now(),
            signerKeyID: identity.keys.publicKeys.keyID
        )
        let url = layout.head(identity.deviceID)
        try folderProbe.willWrite(url)
        try folderProbe.writeData(head.sealed(syncKey: found.key, signedBy: identity.keys), url)
    }

    // MARK: Reading

    private func read(_ found: SyncGroup) async throws {
        NotificationCenter.default.post(name: SyncJournal.syncBatchDidBeginNotification, object: container)
        defer { NotificationCenter.default.post(name: SyncJournal.syncBatchDidEndNotification, object: container) }
        let others = found.devices.filter { $0.deviceID != identity.deviceID }.map(\.deviceID)
        var waiting = false
        var received = 0
        var firstFailure: (any Error)?
        for device in others {
            do {
                let outcome = try await readDevice(device, found)
                waiting = waiting || outcome.waiting
                received += outcome.applied
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                // One Mac's damaged or refused file must not stop the others from being read.
                firstFailure = firstFailure ?? error
            }
        }
        if received > 0 { lastReceived = now() }
        readAppCatalogs(of: others, found)
        if await hasUploadQuotaError() { return set(.storageFull(isICloud: true)) }
        if let firstFailure { throw firstFailure }
        if waiting { return set(.waitingForFolder) }
        if !others.isEmpty, let since = lastReceived ?? group?.devices.map(\.createdAt).max(),
           now().timeIntervalSince(since) > timing.quietAfter
        {
            return set(.nothingNew(since: since))
        }
        set(.upToDate(now()))
    }

    static func reason(_ error: SyncError) -> String {
        SyncCopy.refusal(error)
    }
}

private extension SyncFolderService {
    func readDevice(_ device: String, _ found: SyncGroup) async throws -> (applied: Int, waiting: Bool) {
        let done = water.mark(for: device)?.sequence ?? 0
        let todo = await Self.pendingSegmentsOffMain(logDirectory: layout.log(device).path, after: done)
        var applied = 0
        var pendingWater = water
        var batchRecords: [SyncRecord] = []
        var batchBlobs: [String: Data] = [:]
        var batchHasManifests = false
        var batchBlobBytes = 0

        func flushBatch() async throws {
            guard !batchRecords.isEmpty || batchHasManifests else { return }
            let coalesced = SyncRecordCoalescer.coalesce(batchRecords)
            let blobs = batchBlobs
            let summary = try await storage.applySync(coalesced, blob: { blobs[$0] })
            applied += summary.added + summary.updated + summary.removed
            if summary.clockRefused > 0 { throw SyncError.clockFarAhead }
            guard !stopped else { return }
            water.adoptMark(of: device, from: pendingWater)
            saveWater()
            batchRecords.removeAll(keepingCapacity: true)
            batchBlobs.removeAll(keepingCapacity: true)
            batchHasManifests = false
            batchBlobBytes = 0
        }

        for (index, name) in todo.enumerated() {
            if index == 0 { await prefetchPendingSegments(for: device, todo: todo) }
            try Task.checkCancellation()
            if todo.count > 1 { set(.receiving(done: index, total: todo.count)) }
            let url = layout.log(device).appendingPathComponent(name)
            guard let verified = try await Self.verifySegmentOffMain(
                url: url, found: found, trust: found.trust(pinnedKeys: pinnedKeys), isReadable: isReadable
            ) else {
                // Waiting on iCloud placeholder or wrongEpoch? verifySegmentOffMain distinguishes via enum.
                try await flushBatch()
                return (applied, true)
            }
            guard let segment = verified else { continue }
            guard segment.manifest.deviceID == device else { throw SyncError.badSignature }
            switch try pendingWater.decide(segment.manifest, currentEpoch: found.epoch) {
            case .duplicate: continue
            case .gap:
                try await flushBatch()
                return (applied, true)
            case .apply: break
            }
            guard let (records, blobs) = try await Self.loadSegmentPayloadsOffMain(
                verified: segment, layout: layout, device: device, found: found, isReadable: isReadable
            ) else {
                try await flushBatch()
                return (applied, true)
            }
            try pendingWater.record(segment.manifest)
            batchRecords.append(contentsOf: records)
            for (key, data) in blobs {
                batchBlobs[key] = data
                batchBlobBytes += data.count
            }
            batchHasManifests = true
            if batchRecords.count >= 500 || batchBlobBytes >= 32 * 1024 * 1024 { try await flushBatch() }
        }
        try await flushBatch()
        return (applied, false)
    }

    func prefetchPendingSegments(for device: String, todo: [String]) async {
        guard todo.count > 1 else { return }
        let prefetchURLs = todo.prefix(50).map { layout.log(device).appendingPathComponent($0) }
        await Self.prefetchSegmentsOffMain(urls: prefetchURLs, isReadable: isReadable)
    }

    func reloadGroupOffMain(preferring joined: Data) async throws -> SyncGroup? {
        if case let .ready(reloaded) = try await Self.openGroupOffMain(
            layout: layout, keyStore: keyStore, preferring: joined
        ) {
            return reloaded
        }
        return nil
    }
}
