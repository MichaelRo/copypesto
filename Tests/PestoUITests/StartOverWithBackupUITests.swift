// SPDX-License-Identifier: MIT
import XCTest

final class StartOverWithBackupUITests: PestoUITestCase {
    func test_whenClearEverythingIsChosenWithActiveBackup_thenItOffersKeepOrDeleteBackup() {
        let backupDir = workDirectory.appendingPathComponent("backup", isDirectory: true)
        try? FileManager.default.createDirectory(at: backupDir, withIntermediateDirectories: true)
        launch(defaults: [
            "hasOnboarded": "true",
            "autoBackupEnabled": "true",
            "autoBackupFolder": backupDir.path,
            "autoBackupProtection": "Recovery key only",
            "uitestAuthenticationGranted": "true"
        ])

        send(.openSettings)
        XCTAssertTrue(settingsWindow.waitUntilExists(timeout: 10))
        element(AccessibilityID.settingsSidebar("Data")).click()

        let clear = element(AccessibilityID.clearEverythingButton)
        XCTAssertTrue(clear.waitUntilExists(timeout: 5))
        clear.click()

        let keepBackup = app.buttons["Clear and Keep Backup"].firstMatch
        XCTAssertTrue(keepBackup.waitUntilExists(timeout: 5), "clearing with active backup offers to keep backup")
        XCTAssertTrue(app.buttons["Clear and Delete Backup"].firstMatch.exists)
        keepBackup.click()
        waitForNonExistence(keepBackup, timeout: 10, "confirmation dialog closes")

        showOverlay(expectingCards: false)
        XCTAssertTrue(
            waitForCondition(timeout: 10) { !self.cards.firstMatch.exists },
            "history is cleared after confirmation"
        )
    }
}
