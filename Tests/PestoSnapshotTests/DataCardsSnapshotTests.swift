// SPDX-License-Identifier: MIT
import AppKit
import SnapshotTesting
import SwiftData
import SwiftUI
import XCTest
@testable import Pesto
@testable import PestoCore

/// The Backup and Sync cards of Settings → Data (ADR 0012), both off, as a grouped form. Baselines are OS-specific
/// (see `ClipboardCardTests`).
@MainActor
final class DataCardsSnapshotTests: XCTestCase {
    private func makeController(secrets: any SecretStoring = SnapshotSecrets()) throws -> SyncController {
        let container = try ModelContainerSetup.makeInMemory()
        var environment = SyncController.Environment(
            container: container, storage: StorageService(modelContainer: container),
            folder: URL(fileURLWithPath: "/Users/Shared/Pesto Snapshots/Pesto/Pesto Sync"),
            keyStore: ThisDeviceSyncKeyStore(secrets: secrets), deviceKeys: KeychainDeviceKeyStore(secrets: secrets),
            highWater: SealedHighWaterStore(url: FileManager.default.temporaryDirectory
                .appendingPathComponent("pesto-snap-hw")),
            defaults: AppDefaults.store, deviceID: "mac-a", deviceName: "Alex’s MacBook Air"
        )
        environment.timing.pollInterval = .seconds(3600)
        return SyncController(environment)
    }

    private func snapshot(
        withSync: Bool, size: CGSize, scheme: ColorScheme = .dark, sync: SyncController? = nil,
        file: StaticString = #filePath, testName: String = #function, line: UInt = #line
    ) throws {
        let appState = AppState()
        if withSync { appState.syncController = try sync ?? makeController() }
        let container = try ModelContainerSetup.makeInMemory()
        let form = SwiftUI.Form { BackupSettings() }.formStyle(.grouped)
        let root = form
            .environment(appState)
            .defaultAppStorage(AppDefaults.store)
            .modelContainer(container)
            .frame(width: size.width, height: size.height)
            .background(scheme == .dark ? Color(white: 0.16) : Color(white: 0.96))
            .environment(\.colorScheme, scheme)
        let controller = NSHostingController(rootView: root.inBrandAccent())
        controller.view.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        withSnapshotTesting(record: .missing) {
            assertSnapshot(of: controller, as: .image(size: size), file: file, testName: testName, line: line)
        }
    }

    func test_bothOff_dark() throws {
        try snapshot(withSync: true, size: CGSize(width: 600, height: 560))
    }

    func test_bothOff_light() throws {
        try snapshot(withSync: true, size: CGSize(width: 600, height: 560), scheme: .light)
    }

    func test_bothOff_narrow() throws {
        try snapshot(withSync: true, size: CGSize(width: 440, height: 640))
    }

    func test_backupOnly_whenSyncIsUnavailable() throws {
        try snapshot(withSync: false, size: CGSize(width: 600, height: 380))
    }

    /// Both wait for their keys, each with a button of its own.
    func test_bothPaused() throws {
        let backup = AutoBackupSettings()
        defer {
            backup.turnOff()
            AppDefaults.store.set(false, for: Setting.syncEnabled)
        }
        backup.isEnabled = true
        backup.folder = URL(fileURLWithPath: "/Users/Shared/Pesto Snapshots/Pesto")
        backup.problem = .keyClosed
        AppDefaults.store.set(true, for: Setting.syncEnabled)
        let sync = try makeController(secrets: ClosedSecrets())
        sync.resumeIfEnabled()

        XCTAssertEqual(sync.status, .keyClosed)
        try snapshot(withSync: true, size: CGSize(width: 600, height: 760), sync: sync)
    }
}

private struct ClosedSecrets: SecretStoring {
    func read(service _: String, account _: String) throws -> Data? {
        throw KeychainSecretStore.Failure(status: errSecAuthFailed)
    }

    func write(_: Data, service _: String, account _: String) throws {}
    func delete(service _: String, account _: String) {}
}
