// SPDX-License-Identifier: MIT
import XCTest

@MainActor
final class SyncLiveExchangeUITests: MobileUITestCase {
    private var syncParentDir = FileManager.default.temporaryDirectory
    private var syncFolderPath: String {
        syncParentDir.appendingPathComponent("Pesto Sync", isDirectory: true).path
    }

    override func setUp() async throws {
        try await super.setUp()
        syncParentDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("pesto-mobile-live-sync-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: syncParentDir, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: syncParentDir)
        try await super.tearDown()
    }

    private func openSyncSettings(app: XCUIApplication) {
        element(MobileAccessibilityID.settingsButton, in: app).tap()
        let syncLink = element(MobileAccessibilityID.syncSettingsLink, in: app)
        for _ in 0..<8 where !syncLink.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(syncLink.waitForExistence(timeout: timeout))
        syncLink.tap()
        XCTAssertTrue(element(MobileAccessibilityID.syncStatus, in: app).waitForExistence(timeout: timeout))
    }

    func test_whenDeviceTurnsOnSync_thenSecondEmptyDeviceJoinsAndPullsClips() {
        let runID = UUID().uuidString
        let recoveryKey = publishSyncClipsFromDeviceA(runID: runID)
        joinAndVerifyDeviceB(runID: runID, recoveryKey: recoveryKey)
    }

    private func publishSyncClipsFromDeviceA(runID: String) -> String {
        let appA = launch(environment: [
            "PESTO_UITEST_SESSION": "mobile-sync-a-\(runID)",
            "PESTO_UITEST_SYNC_FOLDER": syncFolderPath,
            "PESTO_UITEST_DEFAULT_syncEnabled": "false",
            "PESTO_UITEST_DEFAULT_uitestAuthenticationGranted": "true"
        ])
        waitForSeededClips(in: appA)
        openSyncSettings(app: appA)

        let turnOn = element(MobileAccessibilityID.syncTurnOnButton, in: appA)
        XCTAssertTrue(turnOn.waitForExistence(timeout: timeout))
        turnOn.tap()
        let confirm = appA.buttons["Turn On"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: timeout))
        confirm.tap()

        let keyText = element(MobileAccessibilityID.syncRecoveryKey, in: appA)
        XCTAssertTrue(keyText.waitForExistence(timeout: timeout))
        let recoveryKey = keyText.label.trimmingCharacters(in: .whitespacesAndNewlines)
        XCTAssertFalse(recoveryKey.isEmpty)
        appA.buttons["Done"].firstMatch.tap()

        XCTAssertTrue(
            waitForCondition(timeout: 20) {
                let root = URL(fileURLWithPath: self.syncFolderPath, isDirectory: true)
                guard let files = FileManager.default.enumerator(
                    at: root, includingPropertiesForKeys: nil
                )?.allObjects as? [URL] else { return false }
                return files.contains { $0.pathExtension == "pestolog" }
            },
            "Device A writes sync vault and segments to shared folder"
        )
        appA.terminate()
        return recoveryKey
    }

    private func joinAndVerifyDeviceB(runID: String, recoveryKey: String) {
        let appB = launch(environment: [
            "PESTO_UITEST_SESSION": "mobile-sync-b-\(runID)",
            "PESTO_UITEST_SEED": "empty",
            "PESTO_UITEST_SYNC_FOLDER": syncFolderPath,
            "PESTO_UITEST_DEFAULT_syncEnabled": "false",
            "PESTO_UITEST_DEFAULT_uitestAuthenticationGranted": "true"
        ])
        openSyncSettings(app: appB)

        let turnOnB = element(MobileAccessibilityID.syncTurnOnButton, in: appB)
        XCTAssertTrue(turnOnB.waitForExistence(timeout: timeout))
        turnOnB.tap()
        let confirmB = appB.buttons["Turn On"].firstMatch
        XCTAssertTrue(confirmB.waitForExistence(timeout: timeout))
        confirmB.tap()

        let enterKey = element(MobileAccessibilityID.syncEnterRecoveryKeyButton, in: appB)
        XCTAssertTrue(enterKey.waitForExistence(timeout: timeout))
        enterKey.tap()

        let field = element(MobileAccessibilityID.syncRecoveryKeyField, in: appB)
        XCTAssertTrue(field.waitForExistence(timeout: timeout))
        field.tap()
        field.typeText(recoveryKey)
        appB.buttons["Continue"].firstMatch.tap()

        let join = appB.buttons["Join and Merge"].firstMatch
        XCTAssertTrue(join.waitForExistence(timeout: timeout))
        join.tap()

        let back = appB.navigationBars.buttons["Settings"].firstMatch
        if back.waitForExistence(timeout: timeout) { back.tap() }
        let done = appB.buttons["Done"].firstMatch
        if done.waitForExistence(timeout: timeout) { done.tap() }
        XCTAssertTrue(
            card(containing: "Packing list", in: appB).waitForExistence(timeout: 20),
            "Device B pulls Device A's synced clip over the shared folder"
        )
    }
}
