// SPDX-License-Identifier: MIT
#if DEBUG
import Foundation

/// Seeds deterministic peer sync folders for `-UITestMode` runs (`PESTO_UITEST_SYNC_SEED`).
public enum SyncUITestSeed {
    public static let envKey = "PESTO_UITEST_SYNC_SEED"

    public static func seedIfNeeded(
        folder: URL, localKeyStore: any SyncKeyStoring, defaults: UserDefaults
    ) {
        guard LaunchMode.current == .uiTest,
              let mode = ProcessInfo.processInfo.environment[envKey], !mode.isEmpty else { return }
        let layout = SyncFolderLayout(root: folder)
        let peerSecrets = InMemorySecretStore()
        let peerKeyStore = ThisDeviceSyncKeyStore(secrets: peerSecrets)
        let peer = SyncIdentity(deviceID: "peer-mac", name: "Studio Mac", keys: .generate())
        let metaDir = folder.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: metaDir, withIntermediateDirectories: true)

        switch mode {
        case "peer-group":
            guard case .empty = try? SyncGroupManager.open(layout: layout, keyStore: peerKeyStore, preferring: nil),
                  let made = try? SyncGroupManager.create(
                      layout: layout, identity: peer, keyStore: peerKeyStore
                  ) else { return }
            let offer = SyncPairingOffer.make(
                role: .approve, vaultID: made.group.vault.vaultID, deviceID: peer.deviceID,
                keys: peer.keys.publicKeys, now: .now
            )
            try? Data(made.recoveryKey.utf8).write(
                to: metaDir.appendingPathComponent("peer-recovery-key.txt"), options: .atomic
            )
            try? Data(offer.payload.utf8).write(
                to: metaDir.appendingPathComponent("peer-pairing-code.txt"), options: .atomic
            )
        case "peer-reset":
            guard case .empty = try? SyncGroupManager.open(layout: layout, keyStore: peerKeyStore, preferring: nil),
                  let epoch1 = try? SyncGroupManager.create(
                      layout: layout, identity: peer, keyStore: peerKeyStore
                  ),
                  (try? localKeyStore.saveSyncKey(
                      epoch1.group.key, vaultID: epoch1.group.vault.vaultID, epoch: epoch1.group.epoch
                  )) != nil,
                  let epoch2 = try? SyncGroupManager.reset(
                      layout: layout, from: epoch1.group, identity: peer, keyStore: peerKeyStore
                  ) else { return }
            defaults.set(true, for: Setting.syncEnabled)
            try? Data(epoch2.recoveryKey.utf8).write(
                to: metaDir.appendingPathComponent("peer-recovery-key.txt"), options: .atomic
            )
        default:
            break
        }
    }
}
#endif
