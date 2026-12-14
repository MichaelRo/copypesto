// SPDX-License-Identifier: MIT
import XCTest

@MainActor
final class SyncUITests: MobileUITestCase {
    private var syncParentDir = FileManager.default.temporaryDirectory
    private var syncFolderPath: String {
        syncParentDir.appendingPathComponent("Pesto Sync", isDirectory: true).path
    }

    override func setUp() async throws {
        try await super.setUp()
        syncParentDir = FileManager.default.temporaryDirectory
            .appendingPathComponent("pesto-mobile-sync-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: syncParentDir, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: syncParentDir)
        try await super.tearDown()
    }

    private func openSyncSettings(
        seed: String? = nil, simulatedQR: String? = nil
    )
    -> XCUIApplication {
        var env = [
            "PESTO_UITEST_SYNC_FOLDER": syncFolderPath,
            "PESTO_UITEST_DEFAULT_uitestAuthenticationGranted": "true"
        ]
        if let seed { env["PESTO_UITEST_SYNC_SEED"] = seed }
        if let simulatedQR { env["PESTO_UITEST_SIMULATED_QR"] = simulatedQR }
        let app = launch(environment: env)
        XCTAssertTrue(element(MobileAccessibilityID.clipCard, in: app).waitForExistence(timeout: timeout))
        element(MobileAccessibilityID.settingsButton, in: app).tap()
        let syncLink = element(MobileAccessibilityID.syncSettingsLink, in: app)
        for _ in 0..<8 where !syncLink.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(syncLink.waitForExistence(timeout: timeout))
        syncLink.tap()
        XCTAssertTrue(element(MobileAccessibilityID.syncStatus, in: app).waitForExistence(timeout: timeout))
        return app
    }

    private func scrollTo(_ target: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<6 where !target.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(target.waitForExistence(timeout: timeout))
    }

    private func readSeedFile(_ name: String) throws -> String {
        let url = syncParentDir.appendingPathComponent(name)
        return try String(contentsOf: url, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func test_whenTurningSyncOn_thenRecoveryKeyShows_andTurnOffAndLeaveWork() {
        let app = openSyncSettings()
        let turnOnButton = element(MobileAccessibilityID.syncTurnOnButton, in: app)
        XCTAssertTrue(turnOnButton.waitForExistence(timeout: timeout))
        turnOnButton.tap()

        let confirmTurnOn = app.buttons["Turn On"]
        XCTAssertTrue(confirmTurnOn.waitForExistence(timeout: timeout))
        confirmTurnOn.tap()

        let keyText = element(MobileAccessibilityID.syncRecoveryKey, in: app)
        XCTAssertTrue(keyText.waitForExistence(timeout: timeout))
        XCTAssertFalse(keyText.label.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        app.buttons["Done"].tap()

        let turnOff = element(MobileAccessibilityID.syncTurnOffButton, in: app)
        scrollTo(turnOff, in: app)
        turnOff.tap()
        XCTAssertTrue(turnOnButton.waitForExistence(timeout: timeout))

        turnOnButton.tap()
        XCTAssertTrue(confirmTurnOn.waitForExistence(timeout: timeout))
        confirmTurnOn.tap()
        let joinButton = app.buttons["Join and Merge"]
        if joinButton.waitForExistence(timeout: 5) {
            joinButton.tap()
        } else if app.buttons["Done"].waitForExistence(timeout: 2) {
            app.buttons["Done"].tap()
        }

        let leave = element(MobileAccessibilityID.syncLeaveButton, in: app)
        scrollTo(leave, in: app)
        leave.tap()
        let confirmLeave = app.buttons["Leave Sync"].firstMatch
        XCTAssertTrue(confirmLeave.waitForExistence(timeout: timeout))
        confirmLeave.tap()

        XCTAssertTrue(turnOnButton.waitForExistence(timeout: timeout))
    }

    func test_whenPeerGroupExists_thenPairingOptionsAndRecoveryKeyJoinWork() throws {
        let app = openSyncSettings(seed: "peer-group")
        let turnOnButton = element(MobileAccessibilityID.syncTurnOnButton, in: app)
        XCTAssertTrue(turnOnButton.waitForExistence(timeout: timeout))
        turnOnButton.tap()
        let confirmTurnOn = app.buttons["Turn On"]
        XCTAssertTrue(confirmTurnOn.waitForExistence(timeout: timeout))
        confirmTurnOn.tap()

        // Flow: Compare words (8 words)
        let askDevice = element(MobileAccessibilityID.syncAskAnotherDeviceButton, in: app)
        XCTAssertTrue(askDevice.waitForExistence(timeout: timeout))
        askDevice.tap()
        XCTAssertTrue(element(MobileAccessibilityID.syncPairingWords, in: app).waitForExistence(timeout: timeout))
        app.buttons["Cancel"].tap()

        // Re-open needsKey and check Show Pairing Code (QR)
        XCTAssertTrue(turnOnButton.waitForExistence(timeout: timeout))
        turnOnButton.tap()
        XCTAssertTrue(confirmTurnOn.waitForExistence(timeout: timeout))
        confirmTurnOn.tap()
        let showCode = element(MobileAccessibilityID.syncShowPairingCodeButton, in: app)
        XCTAssertTrue(showCode.waitForExistence(timeout: timeout))
        showCode.tap()
        XCTAssertTrue(element(MobileAccessibilityID.syncPairingCodeImage, in: app).waitForExistence(timeout: timeout))
        app.buttons["Done"].tap()

        // Re-open needsKey and test invalid then valid Recovery Key
        XCTAssertTrue(turnOnButton.waitForExistence(timeout: timeout))
        turnOnButton.tap()
        XCTAssertTrue(confirmTurnOn.waitForExistence(timeout: timeout))
        confirmTurnOn.tap()
        let enterKey = element(MobileAccessibilityID.syncEnterRecoveryKeyButton, in: app)
        XCTAssertTrue(enterKey.waitForExistence(timeout: timeout))
        enterKey.tap()

        let field = element(MobileAccessibilityID.syncRecoveryKeyField, in: app)
        XCTAssertTrue(field.waitForExistence(timeout: timeout))
        field.tap()
        field.typeText("not-a-valid-key")
        app.buttons["Continue"].tap()
        let doneError = app.buttons["Done"]
        XCTAssertTrue(doneError.waitForExistence(timeout: timeout), "invalid recovery key shows error sheet")
        doneError.tap()

        XCTAssertTrue(turnOnButton.waitForExistence(timeout: timeout))
        turnOnButton.tap()
        XCTAssertTrue(confirmTurnOn.waitForExistence(timeout: timeout))
        confirmTurnOn.tap()
        XCTAssertTrue(enterKey.waitForExistence(timeout: timeout))
        enterKey.tap()
        XCTAssertTrue(field.waitForExistence(timeout: timeout))
        field.tap()
        try field.typeText(readSeedFile("peer-recovery-key.txt"))
        app.buttons["Continue"].tap()

        let join = app.buttons["Join and Merge"]
        XCTAssertTrue(join.waitForExistence(timeout: timeout))
        join.tap()

        let list = element(MobileAccessibilityID.syncDeviceList, in: app)
        XCTAssertTrue(list.waitForExistence(timeout: timeout))
        XCTAssertTrue(
            app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Studio Mac"))
                .firstMatch.waitForExistence(timeout: timeout)
        )
    }

    func test_whenPeerGroupExists_andSimulatedQRScanned_thenFlowAStartsWaiting() {
        let app = openSyncSettings(seed: "peer-group", simulatedQR: "peer-pairing-code")
        let turnOnButton = element(MobileAccessibilityID.syncTurnOnButton, in: app)
        XCTAssertTrue(turnOnButton.waitForExistence(timeout: timeout))
        turnOnButton.tap()
        let confirmTurnOn = app.buttons["Turn On"]
        XCTAssertTrue(confirmTurnOn.waitForExistence(timeout: timeout))
        confirmTurnOn.tap()

        let scanCode = element(MobileAccessibilityID.syncScanPairingCodeButton, in: app)
        XCTAssertTrue(scanCode.waitForExistence(timeout: timeout))
        scanCode.tap()

        // Flow A transitions from scanner into waitingForApproval ("Waiting for …")
        XCTAssertTrue(
            app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "Studio Mac"))
                .firstMatch.waitForExistence(timeout: timeout)
        )
        app.buttons["Cancel"].tap()
    }

    func test_whenPeerResetSync_thenRejoinControlsShow_andRecoveryKeyAndResetWork() throws {
        let app = openSyncSettings(seed: "peer-reset")

        let enterKey = element(MobileAccessibilityID.syncEnterRecoveryKeyButton, in: app)
        XCTAssertTrue(enterKey.waitForExistence(timeout: timeout), "Enter Recovery Key must show in Rejoin sync")
        XCTAssertTrue(element(MobileAccessibilityID.syncAskAnotherDeviceButton, in: app).exists)
        XCTAssertTrue(element(MobileAccessibilityID.syncScanPairingCodeButton, in: app).exists)
        XCTAssertTrue(element(MobileAccessibilityID.syncShowPairingCodeButton, in: app).exists)

        enterKey.tap()
        let field = element(MobileAccessibilityID.syncRecoveryKeyField, in: app)
        XCTAssertTrue(field.waitForExistence(timeout: timeout))
        field.tap()
        try field.typeText(readSeedFile("peer-recovery-key.txt"))
        app.buttons["Continue"].tap()

        let join = app.buttons["Join and Merge"]
        if join.waitForExistence(timeout: 5) {
            join.tap()
        }

        XCTAssertTrue(enterKey.waitForNonExistence(timeout: timeout))

        // Reset Sync from active state rotates key and keeps sync enabled
        let reset = element(MobileAccessibilityID.syncResetButton, in: app)
        scrollTo(reset, in: app)
        reset.tap()
        let confirmReset = app.buttons["Reset Sync"].firstMatch
        XCTAssertTrue(confirmReset.waitForExistence(timeout: timeout))
        confirmReset.tap()

        let rotatedKey = element(MobileAccessibilityID.syncRecoveryKey, in: app)
        XCTAssertTrue(rotatedKey.waitForExistence(timeout: timeout))
        app.buttons["Done"].tap()
        XCTAssertTrue(element(MobileAccessibilityID.syncTurnOffButton, in: app).exists)
    }
}
