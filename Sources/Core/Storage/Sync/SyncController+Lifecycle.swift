// SPDX-License-Identifier: MIT
import Foundation
import SwiftData

public extension SyncController {
    /// Turns sync off and leaves the group: this Mac's own files go from the folder and its marks are forgotten. The
    /// other Macs keep everything, and clips already on this Mac stay.
    func leave() {
        cancelInFlightTurnOn()
        cancelPairingCode()
        if let me = identity ?? (try? loadIdentity()) {
            if let message = removeThisMacFromFolder(me.deviceID) {
                lastFailureRetryAction = .none
                lastFailureCanReset = false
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
            // Signed when this device still holds the key; peers ignore unsigned markers so a folder provider cannot
            // erase rollback protection by planting an empty file.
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

    func reset() async {
        guard !isResetting else { return }
        cancelInFlightTurnOn()
        cancelPairingCode()
        let generation = turnOnGeneration
        isResetting = true
        defer {
            if generation == turnOnGeneration { isResetting = false }
        }
        do {
            let me = try loadIdentity()
            let folder = env.folder
            let keyStore = env.keyStore
            let now = env.now()
            let joined = env.highWater.load().vaultFloor.flatMap { Data(hexString: $0.vaultID) }
            let next: (group: SyncGroup, recoveryKey: String)? = try await Task.detached(priority: .userInitiated) {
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
            }.value
            guard generation == turnOnGeneration else { return }
            guard let next else { return }
            flow = .recoveryKey(next.recoveryKey)
            try? FileManager.default.removeItem(at: SyncFolderLayout(root: folder).joinRequest(me.deviceID))
            if !isEnabled || service == nil {
                enable()
            }
            await syncNow()
        } catch {
            guard generation == turnOnGeneration else { return }
            lastFailureRetryAction = .reset
            lastFailureCanReset = false
            flow = .failed(Self.describe(error, device: env.deviceKind))
        }
    }

    internal static func publicIdentities(_ layout: SyncFolderLayout) -> [SyncPublicIdentity] {
        layout.deviceIDs().compactMap { id in
            SyncSmallFile.read(layout.identity(id)).flatMap { try? SyncPublicIdentity.parse($0) }
        }
    }

    internal static func describe(_ error: any Error, device: SyncDeviceKind = .mac) -> String {
        switch error {
        case SyncKeyStoreError.entitlementMissing: "This build cannot use iCloud Keychain. Use a recovery key instead."
        case SyncKeyStoreError.locked: SyncCopy.keychainLocked(device)
        case SyncKeyStoreError.conflict:
            "Another device updated this sync’s key in iCloud Keychain. "
                + "Give iCloud Drive a moment to finish syncing, then try again."
        default: "Sync could not continue: \(error.localizedDescription)"
        }
    }
}
