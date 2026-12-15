// SPDX-License-Identifier: MIT
import XCTest

final class CrossPlatformSyncUITests: PestoUITestCase {
    private func requiredEnv(_ key: String) throws -> String {
        let env = ProcessInfo.processInfo.environment
        guard let value = env[key] ?? env["TEST_RUNNER_\(key)"], !value.isEmpty else {
            throw XCTSkip("\(key) is not set (run via scripts/test-cross-platform-sync.sh)")
        }
        return value
    }

    private func openDataSyncSettings() {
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
    }

    func test_whenMacPublishesCrossPlatformSync_thenWritesVaultKeyAndMarkerClip() throws {
        let syncFolderPath = try requiredEnv("PESTO_XPLAT_SYNC_FOLDER")
        let marker = try requiredEnv("PESTO_XPLAT_MAC_MARKER")

        launch(
            defaults: ["hasOnboarded": "true", "syncEnabled": "false", "syncFolderPath": syncFolderPath]
        )
        copyToClipboard(marker)
        showOverlay()
        _ = waitForCapture(containing: marker, timeout: 10)
        openDataSyncSettings()

        let keyText = element(AccessibilityID.syncRecoveryKeyText)
        XCTAssertTrue(keyText.waitUntilExists(timeout: 15), "Mac peer generates a sync recovery key")
        let recoveryKey = (keyText.value as? String ?? keyText.label)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        XCTAssertFalse(recoveryKey.isEmpty)
        FileHandle.standardOutput.write(Data("XPLAT_RECOVERY_KEY=\(recoveryKey)\n".utf8))
        app.buttons["Done"].firstMatch.click()

        let status = element(AccessibilityID.syncStatus)
        XCTAssertTrue(
            waitForCondition(timeout: 20) {
                guard status.exists else { return false }
                let text = (status.value as? String ?? status.label).lowercased()
                return text.contains("up to date")
            },
            "Mac finishes pushing initial vault and .pestolog segment"
        )
        app.terminate()
    }

    func test_whenMacJoinsCrossPlatformSync_thenPullsPhoneAndPadClips() throws {
        let syncFolderPath = try requiredEnv("PESTO_XPLAT_SYNC_FOLDER")
        let recoveryKey = try requiredEnv("PESTO_XPLAT_RECOVERY_KEY")
        let phoneMarker = try requiredEnv("PESTO_XPLAT_PHONE_MARKER")
        let padMarker = try requiredEnv("PESTO_XPLAT_PAD_MARKER")

        launch(
            seed: "empty",
            defaults: ["hasOnboarded": "true", "syncEnabled": "false", "syncFolderPath": syncFolderPath]
        )
        openDataSyncSettings()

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
            card(containing: phoneMarker).waitUntilExists(timeout: 20),
            "Mac peer pulls iPhone clip (\(phoneMarker)) over shared sync folder"
        )
        XCTAssertTrue(
            card(containing: padMarker).waitUntilExists(timeout: 20),
            "Mac peer pulls iPad clip (\(padMarker)) over shared sync folder"
        )
    }
}
