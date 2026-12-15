// SPDX-License-Identifier: MIT
import XCTest

final class BackupEndToEndUITests: PestoUITestCase {
    func test_whenRealBackupIsCreated_thenEmptyMacRestoresClipsFromThatBackup() throws {
        let backupDir = workDirectory.appendingPathComponent("Backups", isDirectory: true)
        try FileManager.default.createDirectory(at: backupDir, withIntermediateDirectories: true)
        let runID = UUID().uuidString

        let (backupFile, recoveryKey) = try createEncryptedBackup(in: backupDir, runID: runID)
        restoreAndVerify(backupFile: backupFile, recoveryKey: recoveryKey, runID: runID)
    }

    private func createEncryptedBackup(in backupDir: URL, runID: String) throws -> (URL, String) {
        launch(
            defaults: [
                "hasOnboarded": "true",
                "autoBackupEnabled": "false",
                "uitestAuthenticationGranted": "true"
            ],
            extraEnvironment: [
                "PESTO_UITEST_SESSION": "backup-source-\(runID)",
                "PESTO_UITEST_BACKUP_FOLDER": backupDir.path
            ]
        )
        app.activate()
        send(.openSettings)
        XCTAssertTrue(settingsWindow.waitUntilExists(timeout: 10))
        let dataTab = element(AccessibilityID.settingsSidebar("Data"))
        XCTAssertTrue(dataTab.waitUntilExists(timeout: 10))
        dataTab.click()

        let backupSwitch = element(AccessibilityID.backupSwitch)
        if !backupSwitch.waitUntilExists(timeout: 5) { dataTab.click() }
        XCTAssertTrue(backupSwitch.waitUntilExists(timeout: 10))
        backupSwitch.click()

        let chooseFolder = settingsWindow.sheets.firstMatch.buttons["Choose Folder\u{2026}"].firstMatch
        XCTAssertTrue(chooseFolder.waitUntilExists(timeout: 5))
        chooseFolder.click()

        let save = element(AccessibilityID.backupSaveButton)
        XCTAssertTrue(save.waitUntilExists(timeout: 5))
        save.click()

        let backUpNow = element(AccessibilityID.autoBackupNowButton)
        XCTAssertTrue(backUpNow.waitUntilExists(timeout: 10))
        if let done = settingsWindow.sheets.firstMatch.buttons["Done"].firstMatch as XCUIElement?,
           done.waitUntilExists(timeout: 2)
        {
            done.click()
        }

        var backupFile: URL?
        XCTAssertTrue(
            waitForCondition(timeout: 20) {
                let files = (try? FileManager.default.contentsOfDirectory(
                    at: backupDir, includingPropertiesForKeys: nil
                )) ?? []
                backupFile = files.first { $0.pathExtension == "pestobackup" }
                return backupFile != nil
            },
            "Back Up Now writes a .pestobackup file"
        )
        let resolvedBackup = try XCTUnwrap(backupFile)
        let recoveryKey = readRecoveryKeyFromSheet()
        app.terminate()
        return (resolvedBackup, recoveryKey)
    }

    private func readRecoveryKeyFromSheet() -> String {
        let showKey = element(AccessibilityID.showRecoveryKeyButton)
        XCTAssertTrue(showKey.waitUntilExists(timeout: 10))
        showKey.click()
        let keySheet = settingsWindow.sheets.firstMatch
        XCTAssertTrue(
            keySheet.staticTexts["Your recovery key"].waitUntilExists(timeout: 10),
            "backup recovery key sheet opens"
        )
        let keyElement = keySheet.staticTexts.matching(
            NSPredicate(format: "label CONTAINS '-' OR value CONTAINS '-'")
        ).firstMatch
        XCTAssertTrue(keyElement.waitUntilExists(timeout: 5))
        let recoveryKey = ((keyElement.value as? String) ?? keyElement.label)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        XCTAssertFalse(recoveryKey.isEmpty, "recovery key is shown in sheet")
        keySheet.buttons["Done"].firstMatch.click()
        return recoveryKey
    }

    private func restoreAndVerify(backupFile: URL, recoveryKey: String, runID: String) {
        launch(
            seed: "empty",
            defaults: ["hasOnboarded": "true"],
            extraEnvironment: [
                "PESTO_UITEST_SESSION": "backup-restore-\(runID)",
                "PESTO_UITEST_BACKUP_FILE": backupFile.path
            ]
        )
        send(.openSettings)
        XCTAssertTrue(settingsWindow.waitUntilExists(timeout: 10))
        element(AccessibilityID.settingsSidebar("Data")).click()

        let restoreButton = element(AccessibilityID.restoreBackupButton)
        XCTAssertTrue(restoreButton.waitUntilExists(timeout: 10))
        restoreButton.click()

        let choose = settingsWindow.sheets.firstMatch.buttons["Choose Backup\u{2026}"].firstMatch
        XCTAssertTrue(choose.waitUntilExists(timeout: 5))
        choose.click()

        let recoveryRadio = settingsWindow.sheets.firstMatch.radioButtons["Recovery key"].firstMatch
        if recoveryRadio.waitUntilExists(timeout: 2) {
            recoveryRadio.click()
        }

        let secretField = settingsWindow.sheets.firstMatch.secureTextFields.firstMatch
        let plainField = settingsWindow.sheets.firstMatch.textFields.firstMatch
        if secretField.waitUntilExists(timeout: 2) {
            secretField.click()
            secretField.typeText(recoveryKey)
        } else if plainField.waitUntilExists(timeout: 2) {
            plainField.click()
            plainField.typeText(recoveryKey)
        }

        let open = settingsWindow.sheets.firstMatch.buttons["Open"].firstMatch
        XCTAssertTrue(open.waitUntilExists(timeout: 5))
        open.click()

        let restoreConfirm = settingsWindow.sheets.firstMatch.buttons["Restore"].firstMatch
        XCTAssertTrue(restoreConfirm.waitUntilExists(timeout: 15))
        restoreConfirm.click()

        let done = settingsWindow.sheets.firstMatch.buttons["Done"].firstMatch
        XCTAssertTrue(done.waitUntilExists(timeout: 15))
        done.click()

        showOverlay(expectingCards: false)
        XCTAssertTrue(
            cards.firstMatch.waitUntilExists(timeout: 15),
            "restored Mac displays clips from the encrypted backup"
        )
        XCTAssertGreaterThan(cards.count, 0)
    }
}
