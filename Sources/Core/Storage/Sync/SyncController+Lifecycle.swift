// SPDX-License-Identifier: MIT
import Foundation
import SwiftData

public extension SyncController {
    /// Turns sync off and leaves the group: this Mac's own files go from the folder and its marks are forgotten. The
    /// other Macs keep everything, and clips already on this Mac stay.
    func leave() {
        cancelInFlightTurnOn()
        cancelPairingCode()
        // Stop background sync work before removing this device's folder so an in-flight write cannot recreate it.
        let runningService = service
        runningService?.stop()
        if let message = removeThisMacFromFolder() {
            if isEnabled { runningService?.start() }
            lastFailureRetryAction = .none
            lastFailureCanReset = false
            flow = .failed(message)
            return
        }
        FeatureKeys.forgetSync()
        service = nil
        peerDeviceNames = [:]
        devices = []
        postQuantumReadiness = .notApplicable
        SyncJournal.disable(for: env.container)
        SyncClock.clearPersisted(in: env.defaults)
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

    /// What sync would have to read to open the group in its folder, or in one the person picked.
    func keys(in folder: URL? = nil) -> FeatureKeys {
        let layout = SyncFolderLayout(root: folder ?? env.folder)
        let joined = env.highWater.load().vaultFloor.flatMap { Data(hexString: $0.vaultID) }
        return .sync { SyncGroupManager.vaults(layout: layout, preferring: joined).first }
    }

    /// Leaving needs the keys: the others believe only a signed goodbye, and without this Mac's ID its files would stay
    /// behind for good. Nil when the keys are not there at all, which no later try would change.
    private func openForLeaving() throws -> (me: SyncIdentity, group: SyncGroup?)? {
        do {
            let me = try identity ?? loadIdentity()
            guard case let .ready(group) = try openGroup() else { return (me, nil) }
            return (me, group)
        } catch let failure as KeychainSecretStore.Failure where failure.needsPerson {
            throw failure
        } catch SyncKeyStoreError.locked {
            throw SyncKeyStoreError.locked
        } catch {
            return identity.map { ($0, nil) }
        }
    }

    /// Says in the folder that this Mac left (so the others take over its clips), then removes its folder. Returns what
    /// went wrong, in words, or nil.
    private func removeThisMacFromFolder() -> String? {
        let opened: (me: SyncIdentity, group: SyncGroup?)?
        do { opened = try openForLeaving() } catch { return SyncCopy.keysNeededToLeave(env.deviceKind) }
        guard let (me, group) = opened else { return nil }
        let deviceID = me.deviceID
        let layout = SyncFolderLayout(root: env.folder)
        let folder = layout.device(deviceID)
        do {
            let marker = layout.leftMarker(deviceID)
            try FileManager.default.createDirectory(
                at: marker.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            // Signed when this device still holds the key; peers ignore unsigned markers so a folder provider cannot
            // erase rollback protection by planting an empty file.
            var signature = Data()
            if let group {
                signature = try SyncDeparture.signed(
                    vaultID: group.vault.vaultID, epoch: group.epoch, deviceID: deviceID, by: me.keys
                )
            }
            try SyncFolderService.defaultWriteData(signature, to: marker)
            if FileManager.default.fileExists(atPath: folder.path) { try FileManager.default.removeItem(at: folder) }
            return nil
        } catch {
            return SyncCopy.couldNotLeave(env.deviceKind) + (ErrorSentence.readable(error) ?? "")
        }
    }

    /// Reads the current sync marks before Clear Everything rotates the install key, so they can be re-sealed under
    /// the new key immediately afterwards (`resealHighWater`). Returns nil when marks are unavailable.
    func snapshotHighWater() -> SyncHighWater? {
        if let service, !service.waterUnavailable {
            return service.water
        }
        if case let .loaded(loaded) = env.highWater.loadChecked() {
            return loaded
        }
        return nil
    }

    /// Re-seals sync marks under the current install key after Clear Everything rotated it.
    func resealHighWater(_ saved: SyncHighWater) {
        if let service {
            service.resealWater(saved)
        } else {
            env.highWater.save(saved)
        }
    }

    /// Stops reading and writing while the app is away (an iPhone app in the background) without turning sync off:
    /// the journal keeps stamping, and `resumeIfEnabled` starts again from where it was.
    func suspend() {
        cancelInFlightTurnOn()
        endPairingCode()
        cancelPairingCode()
        service?.stop()
        service = nil
        peerDeviceNames = [:]
        devices = []
        postQuantumReadiness = .notApplicable
    }

    /// Starts sync again at launch when it was on.
    func resumeIfEnabled() {
        guard isEnabled, service == nil, let me = identityToResume() else { return }
        guard !needsFolder else { return waitForFolder(me) }
        enable()
    }

    /// Sync was on, and the folder it used is gone with iCloud Drive: changes are still stamped, so they go out once
    /// there is a folder, and the state says what is missing instead of "Up to date".
    private func waitForFolder(_ me: SyncIdentity) {
        SyncJournal.enable(
            for: env.container, clock: SyncClock(deviceID: me.deviceID, defaults: env.defaults, now: env.now)
        )
        status = .folderMissing
    }

    /// The person let macOS hand the keys over.
    func resumeWithOpenKeys() async {
        resumeIfEnabled()
        await syncNow()
    }

    private func identityToResume() -> SyncIdentity? {
        do {
            return try loadIdentity()
        } catch let failure as KeychainSecretStore.Failure where failure.needsPerson {
            status = .keyClosed
        } catch {
            status = .refused(Self.describe(error, device: env.deviceKind))
        }
        return nil
    }

    /// Starts sync again off `@MainActor` so iCloud Drive identity checks and folder creation never stall app launch.
    func resumeIfEnabledAsync() async {
        guard isEnabled, service == nil, !isTurningOn, !isResetting, let me = identityToResume() else { return }
        guard !needsFolder else { return waitForFolder(me) }
        let generation = turnOnGeneration
        let folder = env.folder
        let layout = SyncFolderLayout(root: folder)
        let work = Task.detached(priority: .utility) {
            guard !Task.isCancelled else { return }
            try? FileManager.default.createDirectory(at: layout.root, withIntermediateDirectories: true)
            guard !Task.isCancelled else { return }
            try? Self.ensurePublishedIdentity(me, in: layout)
        }
        inFlightWork?.cancel()
        inFlightWork = work
        await work.value
        if generation == turnOnGeneration { inFlightWork = nil }
        guard !Task.isCancelled, generation == turnOnGeneration,
              !isTurningOn, !isResetting, isEnabled, service == nil,
              env.folder == folder, identity?.deviceID == me.deviceID else { return }
        enable(prepareFolderSynchronously: false)
    }

    /// Stops reading and writing now and leaves the folder alone.
    func pause() {
        cancelInFlightTurnOn()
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

    internal func openGroup() throws -> SyncGroupOpening {
        let joined = env.highWater.load().vaultFloor.flatMap { Data(hexString: $0.vaultID) }
        return try SyncGroupManager.open(
            layout: SyncFolderLayout(root: env.folder), keyStore: env.keyStore, preferring: joined
        )
    }

    internal func refreshHeldCount() {
        let context = ModelContext(env.container)
        keepsHere = SyncEligibility.staysHereCount(in: context, includeSensitive: includesSecrets)
    }

    func reset() async {
        guard !needsFolder, !isResetting, !refusesWhileLocked() else { return }
        cancelInFlightTurnOn()
        cancelPairingCode()
        let generation = turnOnGeneration
        isResetting = true
        let runningService = service
        let priorSequence = runningService?.ownLast.sequence ?? 0
        runningService?.stop()
        defer {
            if generation == turnOnGeneration { isResetting = false }
        }
        do {
            let me = try loadIdentity()
            let folder = env.folder
            let joined = env.highWater.load().vaultFloor.flatMap { Data(hexString: $0.vaultID) }
            let next = try await runResetOffMain(me: me, folder: folder, joined: joined, generation: generation)
            guard generation == turnOnGeneration else { return }
            guard let next else {
                if isEnabled { runningService?.start() }
                return
            }
            try resetHighWaterIfNeeded(for: next.group, priorSequence: priorSequence)
            showNewRecoveryKey(next.recoveryKey)
            try? FileManager.default.removeItem(at: SyncFolderLayout(root: folder).joinRequest(me.deviceID))
            if !isEnabled || service == nil {
                enable()
            } else {
                service?.start()
            }
            await syncNow()
        } catch {
            guard generation == turnOnGeneration else { return }
            if isEnabled { runningService?.start() }
            lastFailureRetryAction = .reset
            lastFailureCanReset = false
            flow = .failed(Self.describe(error, device: env.deviceKind))
        }
    }

    private func runResetOffMain(
        me: SyncIdentity,
        folder: URL,
        joined: Data?,
        generation: Int
    ) async throws
    -> (group: SyncGroup, recoveryKey: String)? {
        let keyStore = env.keyStore
        let now = env.now()
        let resetTask = Task.detached(priority: .userInitiated) { () throws -> (
            group: SyncGroup,
            recoveryKey: String
        )? in
            try Task.checkCancellation()
            let layout = SyncFolderLayout(root: folder)
            switch try SyncGroupManager.open(layout: layout, keyStore: keyStore, preferring: joined) {
            case let .ready(group):
                return try SyncGroupManager.reset(
                    layout: layout, from: group, identity: me, keyStore: keyStore, now: now
                )
            case let .needsKey(vault):
                return try SyncGroupManager.forceResetWithoutKey(
                    layout: layout, from: vault, identity: me, keyStore: keyStore, now: now
                )
            case .empty:
                return nil
            }
        }
        inFlightWork?.cancel()
        inFlightWork = Task {
            await withTaskCancellationHandler {
                _ = try? await resetTask.value
            } onCancel: {
                resetTask.cancel()
            }
        }
        let next = try await withTaskCancellationHandler {
            try await resetTask.value
        } onCancel: {
            resetTask.cancel()
        }
        if generation == turnOnGeneration { inFlightWork = nil }
        return next
    }

    private func resetHighWaterIfNeeded(for group: SyncGroup, priorSequence: UInt64) throws {
        let needsFreshWater: Bool = switch env.highWater.loadChecked() {
        case .corrupt: true
        case let .loaded(existing): existing.vaultFloor == nil
        case .unavailable: service?.waterLoadFailure == .corrupt
        }
        guard needsFreshWater || service?.waterLoadFailure == .corrupt else { return }
        var fresh = SyncHighWater()
        try fresh.admit(vaultID: group.vault.vaultID, epoch: group.epoch)
        fresh.pendingRestamp = true
        if priorSequence > 0 {
            fresh.recordOwnLogEnd(epoch: group.epoch, sequence: priorSequence, manifestHash: SyncManifest.zeroHash)
        }
        resealHighWater(fresh)
    }

    internal static func publicIdentities(_ layout: SyncFolderLayout) -> [SyncPublicIdentity] {
        layout.deviceIDs().compactMap { id in
            // An identity copied into another device's folder is nobody's.
            SyncSmallFile.read(layout.identity(id)).flatMap { try? SyncPublicIdentity.parse($0) }
                .flatMap { $0.deviceID == id ? $0 : nil }
        }
    }

    internal static func describe(_ error: any Error, device: SyncDeviceKind = .mac) -> String {
        switch error {
        case SyncKeyStoreError.entitlementMissing: "This build cannot use iCloud Keychain. Use a recovery key instead."
        case SyncKeyStoreError.locked: SyncCopy.keychainLocked(device)
        case SyncKeyStoreError.conflict:
            "Another device updated this sync’s key in iCloud Keychain. "
                + "Give iCloud Drive a moment to finish syncing, then try again."
        case let refused as SyncError: SyncCopy.refusal(refused, device: device)
        default: ErrorSentence.joined("Sync could not continue.", error)
        }
    }
}
