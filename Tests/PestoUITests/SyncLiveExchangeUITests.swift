// SPDX-License-Identifier: MIT
import XCTest

final class SyncLiveExchangeUITests: PestoUITestCase {
    func test_whenTwoMacsShareSyncFolder_thenJoiningWithRecoveryKeyPullsLiveClips() throws {
        let syncFolder = workDirectory.appendingPathComponent("SharedSync", isDirectory: true)
        try FileManager.default.createDirectory(at: syncFolder, withIntermediateDirectories: true)
        let runID = UUID().uuidString

        let recoveryKey = publishSyncClipsFromPeerA(syncFolder: syncFolder, runID: runID)
        joinAndVerifyPeerB(syncFolder: syncFolder, recoveryKey: recoveryKey, runID: runID)
    }

    private func publishSyncClipsFromPeerA(syncFolder: URL, runID: String) -> String {
        launch(
            defaults: ["hasOnboarded": "true", "syncEnabled": "false", "syncFolderPath": syncFolder.path],
            extraEnvironment: ["PESTO_UITEST_SESSION": "peer-a-\(runID)"]
        )
        app.activate()
        send(.openSettings)
        XCTAssertTrue(settingsWindow.waitUntilExists(timeout: 10))
        let dataTab = element(AccessibilityID.settingsSidebar("Data"))
        XCTAssertTrue(dataTab.waitUntilExists(timeout: 10))
        dataTab.click()

        let syncSwitch = element(AccessibilityID.syncSwitch)
        if !syncSwitch.waitUntilExists(timeout: 5) { dataTab.click() }
        XCTAssertTrue(syncSwitch.waitUntilExists(timeout: 10))
        let setUp = element(AccessibilityID.syncSetUpButton)
        if setUp.waitUntilExists(timeout: 3) {
            setUp.click()
        } else {
            syncSwitch.click()
        }
        let turnOn = element(AccessibilityID.syncTurnOnButton)
        XCTAssertTrue(turnOn.waitUntilExists(timeout: 5))
        turnOn.click()

        let keyText = element(AccessibilityID.syncRecoveryKeyText)
        XCTAssertTrue(keyText.waitUntilExists(timeout: 15), "Peer A generates a sync recovery key")
        let recoveryKey = (keyText.value as? String ?? keyText.label)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        XCTAssertFalse(recoveryKey.isEmpty)
        app.buttons["Done"].firstMatch.click()

        XCTAssertTrue(
            waitForCondition(timeout: 20) {
                guard let files = FileManager.default.enumerator(
                    at: syncFolder, includingPropertiesForKeys: nil
                )?.allObjects as? [URL] else { return false }
                return files.contains { $0.pathExtension == "pestolog" }
            },
            "Peer A writes sync vault and segments into shared folder"
        )
        app.terminate()
        return recoveryKey
    }

    private func joinAndVerifyPeerB(syncFolder: URL, recoveryKey: String, runID: String) {
        launch(
            seed: "empty",
            defaults: ["hasOnboarded": "true", "syncEnabled": "false", "syncFolderPath": syncFolder.path],
            extraEnvironment: ["PESTO_UITEST_SESSION": "peer-b-\(runID)"]
        )
        app.activate()
        send(.openSettings)
        XCTAssertTrue(settingsWindow.waitUntilExists(timeout: 10))
        let dataTab = element(AccessibilityID.settingsSidebar("Data"))
        XCTAssertTrue(dataTab.waitUntilExists(timeout: 10))
        dataTab.click()
        let syncSwitch = element(AccessibilityID.syncSwitch)
        if !syncSwitch.waitUntilExists(timeout: 5) { dataTab.click() }
        XCTAssertTrue(syncSwitch.waitUntilExists(timeout: 10))
        let setUp = element(AccessibilityID.syncSetUpButton)
        if setUp.waitUntilExists(timeout: 3) {
            setUp.click()
        } else {
            syncSwitch.click()
        }
        let turnOn = element(AccessibilityID.syncTurnOnButton)
        if turnOn.waitUntilExists(timeout: 5) {
            turnOn.click()
        }

        let enterKey = element(AccessibilityID.syncEnterRecoveryKeyButton)
        XCTAssertTrue(enterKey.waitUntilExists(timeout: 10))
        enterKey.click()

        let field = element(AccessibilityID.syncRecoveryKeyField)
        XCTAssertTrue(field.waitUntilExists(timeout: 5))
        field.click()
        field.typeText(recoveryKey)
        app.buttons["Continue"].firstMatch.click()

        let join = element(AccessibilityID.syncJoinButton)
        XCTAssertTrue(join.waitUntilExists(timeout: 10))
        join.click()
        XCTAssertTrue(element(AccessibilityID.syncStatus).waitUntilExists(timeout: 15))

        showOverlay(expectingCards: false)
        XCTAssertTrue(
            cards.firstMatch.waitUntilExists(timeout: 20),
            "Peer B receives Peer A's synced clips over the shared folder"
        )
        XCTAssertGreaterThan(cards.count, 0)
    }
}
