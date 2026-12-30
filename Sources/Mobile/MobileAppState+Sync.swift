// SPDX-License-Identifier: MIT
import Foundation
import PestoCore
import SwiftData
import UIKit

/// Sync's place in the app's life: set up once the history is open, given the folder while the app is in front and
/// stopped when it leaves. A hosted test builds its own; a UI-test launch keeps every key in memory.
extension MobileAppState {
    func syncDidBecomeActive() {
        madeSync()?.activate()
    }

    func syncDidBecomeActiveAsync() async {
        await madeSync()?.activateAsync()
    }

    func syncDidEnterBackground() {
        sync?.deactivate()
        scheduleBackgroundRefresh()
    }

    /// The app's sync, made once the history is open; nil in a hosted test or without a history.
    func madeSync() -> MobileSync? {
        if let sync { return sync }
        let mode = LaunchMode.current
        guard mode != .hostedTests, let container = historyContainer, let storage = storageService else { return nil }
        let created = MobileSync(Self.liveSyncEnvironment(
            container: container, storage: storage, mode: mode, isLocked: syncLockCheck, sourceApps: sourceApps
        ))
        sync = created
        return created
    }

    /// Sync pauses while the history is locked, as on the Mac (ADR 0020).
    var syncLockCheck: @MainActor () -> Bool {
        { [weak self] in self?.isHistoryLockedNow() ?? true }
    }

    static var currentDeviceKind: SyncDeviceKind {
        UIDevice.current.userInterfaceIdiom == .pad ? .iPad : .iPhone
    }

    private static func liveSyncEnvironment(
        container: ModelContainer, storage: StorageService, mode: LaunchMode,
        isLocked: @escaping @MainActor () -> Bool, sourceApps: SourceAppCatalogStore
    )
    -> MobileSync.Environment {
        let defaults = AppDefaults.store
        let kind = currentDeviceKind
        let memory = InMemorySecretStore()
        let isUITest = mode == .uiTest
        let folderSource: any SyncFolderSource
        #if DEBUG
        if isUITest,
           let value = ProcessInfo.processInfo.environment["PESTO_UITEST_SYNC_FOLDER"], !value.isEmpty
        {
            let url = value == "1"
                ? AppPaths.supportDirectory.appendingPathComponent("Pesto Sync", isDirectory: true)
                : URL(fileURLWithPath: value, isDirectory: true)
            folderSource = UITestSyncFolder(url: url)
        } else {
            folderSource = BookmarkedSyncFolder(defaults: defaults)
        }
        #else
        folderSource = BookmarkedSyncFolder(defaults: defaults)
        #endif
        return MobileSync.Environment(
            folder: folderSource, deviceKind: kind, defaults: defaults,
            authenticator: UserAuthenticator.current, grace: .shared,
            makeController: { root in
                let deviceID = DeviceIdentity.current()
                guard deviceID != "unknown" else { return nil }
                let keyStore: any SyncKeyStoring = isUITest
                    ? ThisDeviceSyncKeyStore(secrets: memory) : SyncEntitlement.keyStore()
                #if DEBUG
                if isUITest {
                    SyncUITestSeed.seedIfNeeded(folder: root, localKeyStore: keyStore, defaults: defaults)
                }
                #endif
                var environment = SyncController.Environment(
                    container: container, storage: storage, folder: root,
                    keyStore: keyStore,
                    deviceKeys: isUITest ? KeychainDeviceKeyStore(secrets: memory) : KeychainDeviceKeyStore(),
                    highWater: SealedHighWaterStore(
                        url: AppPaths.supportDirectory.appendingPathComponent("sync-highwater.sealed")
                    ),
                    defaults: defaults, deviceID: deviceID, deviceName: DeviceName.current()
                )
                environment.deviceKind = kind
                environment.isLocked = isLocked
                let controller = SyncController(environment)
                controller.onAppCatalog = { entries in sourceApps.merge(entries) }
                return controller
            },
            didLeave: {
                sourceApps.clear()
                ItemFootLineView.clearIconCache()
            }
        )
    }
}

#if DEBUG
@MainActor
private final class UITestSyncFolder: SyncFolderSource {
    private var url: URL

    init(url: URL) {
        self.url = url
    }

    var hasChosenFolder: Bool {
        true
    }

    func resolve() -> SyncFolderResolution {
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return .ready(url)
    }

    func choose(_ picked: URL) throws -> URL {
        url = picked
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    func relinquish() {}
}
#endif
