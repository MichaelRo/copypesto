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
        let location = SyncFolderLocation.resolve(
            savedPath: AppDefaults.store.value(for: Setting.syncFolderPath),
            iCloudDrive: isUITest ? AppPaths.supportDirectory : AutoBackupSettings.iCloudDriveFolder()
        )
        let folder = if case let .folder(url) = location {
            url
        } else {
            AppPaths.supportDirectory.appendingPathComponent(SyncFolderLocation.folderName, isDirectory: true)
        }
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
        environment.lacksFolder = location == .notChosen
        if isUITest { environment.isInICloudDrive = { _ in true } }
        let state = appState
        environment.isLocked = { state.refusesHistoryChanges }
        let controller = SyncController(environment)
        controller.onClipsRemoved = {
            AutoBackupSettings().lowerBaseline(by: $0.clips, remaining: $0.remaining)
        }
        appState.syncController = controller
        controller.resumeIfEnabled()
    }
}
