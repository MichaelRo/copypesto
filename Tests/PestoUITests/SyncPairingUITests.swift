// SPDX-License-Identifier: MIT
import XCTest

final class SyncPairingUITests: PestoUITestCase {
    private func openDataPane(seed: String) {
        launch(
            defaults: ["hasOnboarded": "true"],
            extraEnvironment: ["PESTO_UITEST_SYNC_SEED": seed]
        )
        app.activate()
        send(.openSettings)
        XCTAssertTrue(settingsWindow.waitUntilExists(timeout: 10))
        let dataTab = element(AccessibilityID.settingsSidebar("Data"))
        XCTAssertTrue(dataTab.waitUntilExists(timeout: 10))
        dataTab.click()
        if !element(AccessibilityID.syncSwitch).waitUntilExists(timeout: 5) {
            dataTab.click()
        }
        XCTAssertTrue(element(AccessibilityID.syncSwitch).waitUntilExists(timeout: 10))
    }

    private func readRecoveryKey() throws -> String {
        let url = workDirectory.appendingPathComponent("peer-recovery-key.txt")
        return try String(contentsOf: url, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    func test_whenPeerGroupExists_thenPairingOptionsAndRecoveryKeyJoinWork() throws {
        openDataPane(seed: "peer-group")
        element(AccessibilityID.syncSwitch).click()
        element(AccessibilityID.syncTurnOnButton).click()

        XCTAssertTrue(element(AccessibilityID.syncShowPairingCodeButton).waitUntilExists(timeout: 10))
        XCTAssertTrue(element(AccessibilityID.syncAskAnotherMacButton).exists)
        XCTAssertTrue(element(AccessibilityID.syncEnterRecoveryKeyButton).exists)

        // Flow: Compare words (8 words)
        element(AccessibilityID.syncAskAnotherMacButton).click()
        XCTAssertTrue(element(AccessibilityID.syncPairingWords).waitUntilExists(timeout: 5))
        app.buttons["Cancel"].click()

        // Re-open Needs Key via Turn On Sync and check Flow B Show Pairing Code
        element(AccessibilityID.syncSwitch).click()
        XCTAssertTrue(element(AccessibilityID.syncTurnOnButton).waitUntilExists(timeout: 5))
        element(AccessibilityID.syncTurnOnButton).click()
        XCTAssertTrue(element(AccessibilityID.syncShowPairingCodeButton).waitUntilExists(timeout: 5))
        element(AccessibilityID.syncShowPairingCodeButton).click()
        XCTAssertTrue(element(AccessibilityID.syncPairingCodeImage).waitUntilExists(timeout: 5))
        app.buttons["Cancel"].click()

        // Re-open Needs Key and enter invalid then valid Recovery Key
        element(AccessibilityID.syncSwitch).click()
        XCTAssertTrue(element(AccessibilityID.syncTurnOnButton).waitUntilExists(timeout: 5))
        element(AccessibilityID.syncTurnOnButton).click()
        XCTAssertTrue(element(AccessibilityID.syncEnterRecoveryKeyButton).waitUntilExists(timeout: 5))
        element(AccessibilityID.syncEnterRecoveryKeyButton).click()
        let field = element(AccessibilityID.syncRecoveryKeyField)
        XCTAssertTrue(field.waitUntilExists(timeout: 5))
        field.click()
        field.typeText("not-a-valid-key")
        app.buttons["Continue"].click()
        XCTAssertTrue(app.buttons["Close"].waitUntilExists(timeout: 5), "invalid recovery key shows error sheet")
        app.buttons["Close"].click()

        element(AccessibilityID.syncSwitch).click()
        XCTAssertTrue(element(AccessibilityID.syncTurnOnButton).waitUntilExists(timeout: 5))
        element(AccessibilityID.syncTurnOnButton).click()
        XCTAssertTrue(element(AccessibilityID.syncEnterRecoveryKeyButton).waitUntilExists(timeout: 5))
        element(AccessibilityID.syncEnterRecoveryKeyButton).click()
        XCTAssertTrue(field.waitUntilExists(timeout: 5))
        field.click()
        try field.typeText(readRecoveryKey())
        app.buttons["Continue"].click()

        let join = element(AccessibilityID.syncJoinButton)
        XCTAssertTrue(join.waitUntilExists(timeout: 10))
        join.click()

        XCTAssertTrue(element(AccessibilityID.syncStatus).waitUntilExists(timeout: 10))
        let list = element(AccessibilityID.syncDeviceList)
        XCTAssertTrue(list.waitUntilExists(timeout: 10))
        XCTAssertTrue(
            list.descendants(matching: .any)
                .matching(NSPredicate(format: "label CONTAINS %@ OR value CONTAINS %@", "Studio Mac", "Studio Mac"))
                .firstMatch
                .waitUntilExists(timeout: 15)
        )
    }

    func test_whenPeerResetSync_thenNeedsKeyRejoinControlsShowAndRecoveryKeyRestoresSync() throws {
        openDataPane(seed: "peer-reset")
        let recoveryKey = try readRecoveryKey()
        XCTAssertEqual(element(AccessibilityID.syncSwitch).value as? Int, 1, "syncSwitch should be ON for peer-reset")
        XCTAssertTrue(element(AccessibilityID.syncStatus).waitUntilExists(timeout: 10))

        let enterKey = element(AccessibilityID.syncEnterRecoveryKeyButton)
        XCTAssertTrue(enterKey.waitUntilExists(timeout: 10), "Enter Recovery Key must appear when peer resets sync")
        XCTAssertTrue(element(AccessibilityID.syncAskAnotherMacButton).exists)
        XCTAssertTrue(element(AccessibilityID.syncShowPairingCodeButton).exists)

        enterKey.click()
        let field = element(AccessibilityID.syncRecoveryKeyField)
        XCTAssertTrue(field.waitUntilExists(timeout: 5))
        field.click()
        field.typeText(recoveryKey)
        app.buttons["Continue"].click()

        let join = element(AccessibilityID.syncJoinButton)
        if join.waitUntilExists(timeout: 5) {
            join.click()
        }

        waitForNonExistence(enterKey, timeout: 10, "rejoining with the new key clears the needsKey controls")
        XCTAssertTrue(element(AccessibilityID.syncStatus).exists)
    }
}
