// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SnapshotTesting
import SwiftData
import SwiftUI
import XCTest
@testable import Pesto

/// The sync sheets and the Sync rows (ADR 0017, the board "Sync: set up, join, pair, states, reset"). Baselines are
/// OS-specific (see `ClipboardCardTests`).
@MainActor
final class SyncSheetsTests: XCTestCase {
    private func makeController(folder: URL? = nil) throws -> SyncController {
        let container = try ModelContainerSetup.makeInMemory()
        // A fixed path, so the folder name in the pictures does not change from run to run; nothing is written there.
        let root = folder ?? URL(fileURLWithPath: "/Users/Shared/Pesto Snapshots/Pesto/Pesto Sync")
        let secrets = SnapshotSecrets()
        var environment = SyncController.Environment(
            container: container, storage: StorageService(modelContainer: container), folder: root,
            keyStore: ThisDeviceSyncKeyStore(secrets: secrets), deviceKeys: KeychainDeviceKeyStore(secrets: secrets),
            highWater: SealedHighWaterStore(url: FileManager.default.temporaryDirectory
                .appendingPathComponent("pesto-snap-hw")),
            defaults: AppDefaults.store, deviceID: "mac-a", deviceName: "Alex’s MacBook Air"
        )
        environment.isInICloudDrive = { _ in true }
        environment.timing.pollInterval = .seconds(3600)
        return SyncController(environment)
    }

    private func snapshot(
        _ view: some View, size: CGSize = CGSize(width: 520, height: 420), scheme: ColorScheme = .dark,
        file: StaticString = #filePath, testName: String = #function, line: UInt = #line
    ) {
        let root = view
            .environment(AppState())
            .defaultAppStorage(AppDefaults.store)
            .background(scheme == .dark ? Color(white: 0.16) : Color(white: 0.96))
            .environment(\.colorScheme, scheme)
        let controller = NSHostingController(rootView: root.inBrandAccent())
        controller.view.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
        withSnapshotTesting(record: .missing) {
            assertSnapshot(
                of: controller, as: .image(perceptualPrecision: 0.99, size: size),
                file: file, testName: testName, line: line
            )
        }
    }

    func test_setUp() throws {
        try snapshot(SyncSetUpSheet(controller: makeController()), size: CGSize(width: 520, height: 470))
    }

    func test_setUp_light() throws {
        try snapshot(
            SyncSetUpSheet(controller: makeController()),
            size: CGSize(width: 520, height: 470),
            scheme: .light
        )
    }

    func test_join() throws {
        try snapshot(SyncJoinSheet(controller: makeController(), thisMac: 1204, group: 3871))
    }

    func test_keychainOff() throws {
        try snapshot(SyncKeychainOffSheet(controller: makeController()), size: CGSize(width: 520, height: 300))
    }

    func test_needsKey() throws {
        try snapshot(SyncNeedsKeySheet(controller: makeController()), size: CGSize(width: 520, height: 400))
    }

    func test_enterKey() throws {
        try snapshot(SyncEnterKeySheet(controller: makeController()), size: CGSize(width: 520, height: 230))
    }

    // MARK: Pairing by code (ADR 0017)

    /// A fixed payload, so the drawn code is the same every run; a real one holds a random secret.
    private let codePayload = "PESTO-PAIR:1:" + String(repeating: "AbCdEfGhIjKlMnOpQrStUvWxYz0123456789-_", count: 4)
    private let codeNow = Date(timeIntervalSince1970: 1_800_000_000)

    private func codeSheet(_ controller: SyncController) -> some View {
        SyncShowCodeSheet(
            controller: controller, payload: codePayload, expiresAt: codeNow.addingTimeInterval(272), now: codeNow
        )
    }

    func test_showCode() throws {
        try snapshot(codeSheet(makeController()), size: CGSize(width: 520, height: 440))
    }

    func test_showCode_light() throws {
        try snapshot(codeSheet(makeController()), size: CGSize(width: 520, height: 440), scheme: .light)
    }

    func test_showCode_coveredWhileShared() throws {
        let state = AppState()
        state.isContentHiddenManually = true
        try snapshot(codeSheet(makeController()).environment(state), size: CGSize(width: 520, height: 440))
    }

    private func pendingByCode(nameInUse: Bool) -> SyncPendingJoin {
        let keys = SyncDeviceKeys.generate()
        let request = SyncJoinRequest(
            deviceID: "iphone-b", name: "Studio iPhone", keys: keys.publicKeys,
            vaultID: Data(count: 16), approverKeyID: "", createdAt: codeNow
        )
        return SyncPendingJoin(request: request, words: [], byCode: true, nameInUse: nameInUse)
    }

    func test_codeAllow() throws {
        try snapshot(
            SyncCodeAllowSheet(controller: makeController(), pending: pendingByCode(nameInUse: false)),
            size: CGSize(width: 520, height: 220)
        )
    }

    func test_codeAllow_nameInUse_light() throws {
        try snapshot(
            SyncCodeAllowSheet(controller: makeController(), pending: pendingByCode(nameInUse: true)),
            size: CGSize(width: 520, height: 260), scheme: .light
        )
    }

    func test_deviceList() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let devices = SyncDeviceEntry.markingSharedNames([
            SyncDeviceEntry(id: "a", name: "Studio Mac", kind: .mac, isThisDevice: true, firstSeen: now),
            SyncDeviceEntry(
                id: "b", name: "iPhone", kind: .iPhone, isThisDevice: false, firstSeen: now,
                lastChange: now.addingTimeInterval(-300),
                addedBy: .init(approverName: "Studio Mac", approverIsThisDevice: true, byCode: true)
            ),
            SyncDeviceEntry(
                id: "c", name: "iPhone", kind: .iPhone, isThisDevice: false,
                firstSeen: now.addingTimeInterval(-86_400 * 30),
                lastChange: now.addingTimeInterval(-86_400 * 9), isVanished: true
            ),
            SyncDeviceEntry(id: "d", name: "iPad", kind: .iPad, isThisDevice: false, firstSeen: now, hasDetails: false)
        ])
        snapshot(
            SyncDeviceRows(devices: devices, now: now).environment(\.locale, Locale(identifier: "en_US")).padding(),
            size: CGSize(width: 520, height: 260)
        )
    }

    func test_codeExpired() throws {
        try snapshot(
            SyncCodeEndedSheet(controller: makeController(), scannedTwice: false), size: CGSize(width: 520, height: 180)
        )
    }

    func test_codeScannedTwice() throws {
        try snapshot(
            SyncCodeEndedSheet(controller: makeController(), scannedTwice: true), size: CGSize(width: 520, height: 200)
        )
    }

    func test_pairing() throws {
        let words = ["amber", "fern", "marble", "river", "quilt", "lantern", "ginger", "copper"]
        try snapshot(
            SyncPairingSheet(controller: makeController(), words: words, approver: "Alex’s Mac mini"),
            size: CGSize(width: 520, height: 280)
        )
    }

    func test_approve() throws {
        let me = SyncDeviceKeys.generate()
        let request = try SyncJoinRequest(
            deviceID: "mac-b", name: "Alex’s MacBook Air", keys: me.publicKeys, vaultID: Data(count: 16),
            createdAt: .now
        ).signed(by: me)
        let words = ["amber", "fern", "marble", "river", "quilt", "lantern", "ginger", "copper"]
        try snapshot(
            SyncApproveSheet(
                controller: makeController(),
                pending: SyncPendingJoin(request: request, words: words)
            ),
            size: CGSize(width: 520, height: 280)
        )
    }

    func test_recoveryKey() throws {
        try snapshot(
            SyncRecoveryKeySheet(controller: makeController(), key: "K7QH-2MXA-9PDW-RT4N-8CVB-3LYE-6ZUJ-5GFS-AB2C"),
            size: CGSize(width: 520, height: 340)
        )
    }

    func test_failed() throws {
        try snapshot(
            SyncFailedSheet(
                controller: makeController(),
                message: "That recovery key does not open the sync in this folder."
            ),
            size: CGSize(width: 520, height: 200)
        )
    }
}

final class SnapshotSecrets: SecretStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var items: [String: Data] = [:]
    func read(service: String, account: String) throws -> Data? {
        lock.withLock { items["\(service)|\(account)"] }
    }

    func write(_ data: Data, service: String, account: String) throws {
        lock.withLock { items["\(service)|\(account)"] = data }
    }

    func delete(service: String, account: String) {
        lock.withLock { _ = items.removeValue(forKey: "\(service)|\(account)") }
    }
}
