// SPDX-License-Identifier: MIT
import XCTest

final class SyncSettingsTests: PestoUITestCase {
    private func openDataPane() {
        launch(defaults: ["hasOnboarded": "true"])
        app.activate()
        send(.openSettings)
        XCTAssertTrue(settingsWindow.waitUntilExists(timeout: 10))
        element(AccessibilityID.settingsSidebar("Data")).click()
    }

    func test_syncIsOffUntilTurnedOn_andTheSheetSaysWhatItDoes() {
        openDataPane()
        let toggle = element(AccessibilityID.syncSwitch)
        XCTAssertTrue(toggle.waitUntilExists(timeout: 5), "no sync switch in the Data pane")
        XCTAssertFalse(element(AccessibilityID.syncStatus).exists, "a sync status shows while sync is off")

        toggle.click()

        XCTAssertTrue(app.staticTexts["Sync with iCloud Drive"].waitUntilExists(timeout: 5))
        XCTAssertTrue(element(AccessibilityID.syncTurnOnButton).exists)
        capture("settings-data-sync-setup", of: settingsWindow)
    }

    func test_whenCancellingSyncSetup_thenSyncSwitchStaysOff() {
        openDataPane()
        let toggle = element(AccessibilityID.syncSwitch)
        XCTAssertTrue(toggle.waitUntilExists(timeout: 5))
        toggle.click()
        XCTAssertTrue(app.staticTexts["Sync with iCloud Drive"].waitUntilExists(timeout: 5))

        app.buttons["Cancel"].firstMatch.click()

        waitForNonExistence(app.staticTexts["Sync with iCloud Drive"], timeout: 5, "setup sheet should dismiss")
        XCTAssertEqual(toggle.value as? Int, 0, "cancelling setup leaves sync off")
        XCTAssertTrue(element(AccessibilityID.syncSetUpButton).exists)
        XCTAssertFalse(element(AccessibilityID.syncStatus).exists)
    }

    func test_turningSyncOn_showsTheRecoveryKey_thenARealStatus_andLeaveTurnsItOff() {
        openDataPane()
        let toggle = element(AccessibilityID.syncSwitch)
        XCTAssertTrue(toggle.waitUntilExists(timeout: 5))
        toggle.click()
        let turnOn = element(AccessibilityID.syncTurnOnButton)
        XCTAssertTrue(turnOn.waitUntilExists(timeout: 5))
        turnOn.click()
        XCTAssertTrue(element(AccessibilityID.syncRecoveryKeyText).waitUntilExists(timeout: 10))
        app.buttons["Done"].click()

        let status = element(AccessibilityID.syncStatus)
        XCTAssertTrue(status.waitUntilExists(timeout: 10), "no sync status after turning sync on")
        XCTAssertFalse(status.label.contains("Connected"), "sync must not claim to be connected: \(status.label)")
        capture("settings-data-sync-on", of: settingsWindow)

        element(AccessibilityID.syncPauseButton).click()
        waitForNonExistence(
            element(AccessibilityID.syncStatus),
            timeout: 5,
            "the sync status stays after Turn Off Sync"
        )
    }

    func test_whenSyncIsOn_thenSecretsToggle_pairingCode_resetAndLeaveWork() {
        openDataPane()
        element(AccessibilityID.syncSwitch).click()
        element(AccessibilityID.syncTurnOnButton).click()
        XCTAssertTrue(app.staticTexts["Your Recovery Key"].waitUntilExists(timeout: 10))
        app.buttons["Done"].click()

        XCTAssertTrue(element(AccessibilityID.syncStatus).waitUntilExists(timeout: 10))
        let secretsToggle = element(AccessibilityID.syncSecretsToggle)
        XCTAssertTrue(secretsToggle.waitUntilExists(timeout: 5))
        secretsToggle.click()

        element(AccessibilityID.syncShowPairingCodeButton).click()
        XCTAssertTrue(element(AccessibilityID.syncPairingCodeImage).waitUntilExists(timeout: 5))
        app.buttons["Cancel"].click()

        element(AccessibilityID.syncResetButton).click()
        let resetConfirm = app.buttons["Reset Sync"].firstMatch
        XCTAssertTrue(resetConfirm.waitUntilExists(timeout: 5))
        resetConfirm.click()
        XCTAssertTrue(element(AccessibilityID.syncRecoveryKeyText).waitUntilExists(timeout: 10))
        app.buttons["Done"].click()
        XCTAssertTrue(element(AccessibilityID.syncStatus).waitUntilExists(timeout: 10))

        element(AccessibilityID.syncLeaveButton).click()
        let leaveConfirm = app.buttons["Leave Sync"].firstMatch
        XCTAssertTrue(leaveConfirm.waitUntilExists(timeout: 5))
        leaveConfirm.click()
        waitForNonExistence(element(AccessibilityID.syncStatus), timeout: 5, "Leave Sync removes the status")
    }
}
