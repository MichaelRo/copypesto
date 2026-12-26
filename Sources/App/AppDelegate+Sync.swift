// SPDX-License-Identifier: MIT
import Foundation
import PestoCore

extension AppDelegate {
    /// Builds the sync controller and, if the person had sync on, starts it again. Normal launches only, and only once
    /// sync is available (ADR 0017). A UI-test launch gets a folder in its own work directory and keys held in memory,
    /// never the Keychain or iCloud Drive.
    func startSyncIfNeeded() {
        let isUITest = LaunchMode.current == .uiTest
        guard LaunchMode.current.usesSystemIntegrations || isUITest,
              let container = appState.historyContainer, let storage = appState.storageService else { return }
        let deviceID = isUITest ? "ui-test-mac-\(RuntimeConfiguration.current.session)" : DeviceIdentity.current()
        guard deviceID != DeviceIdentity.unavailableID else { return }
        let saved: String = AppDefaults.store.value(for: Setting.syncFolderPath)
        let folder = saved.isEmpty
            ?
            (isUITest ? AppPaths.supportDirectory : AutoBackupSettings.iCloudDriveFolder() ?? AppPaths
                .supportDirectory)
            .appendingPathComponent("Pesto Sync", isDirectory: true)
            : URL(fileURLWithPath: saved, isDirectory: true)
        let memory = InMemorySecretStore()
        let keyStore: any SyncKeyStoring = isUITest
            ? ThisDeviceSyncKeyStore(secrets: memory) : SyncEntitlement.keyStore()
        #if DEBUG
        if isUITest {
            SyncUITestSeed.seedIfNeeded(folder: folder, localKeyStore: keyStore, defaults: AppDefaults.store)
        }
        #endif
        var environment = SyncController.Environment(
            container: container, storage: storage, folder: folder,
            keyStore: keyStore,
            deviceKeys: isUITest ? KeychainDeviceKeyStore(secrets: memory) : KeychainDeviceKeyStore(),
            highWater: SealedHighWaterStore(url: AppPaths.supportDirectory
                .appendingPathComponent("sync-highwater.sealed")),
            defaults: AppDefaults.store, deviceID: deviceID, deviceName: Host.current().localizedName ?? "This Mac"
        )
        let state = appState
        environment.isLocked = { state.refusesHistoryChanges }
        let controller = SyncController(environment)
        appState.syncController = controller
        controller.resumeIfEnabled()
    }
}
