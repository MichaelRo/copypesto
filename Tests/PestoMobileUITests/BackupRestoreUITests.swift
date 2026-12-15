// SPDX-License-Identifier: MIT
import XCTest

@MainActor
final class BackupRestoreUITests: MobileUITestCase {
    private var backupFileURL = FileManager.default.temporaryDirectory

    override func setUp() async throws {
        try await super.setUp()
        backupFileURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("pesto-mobile-e2e-\(UUID().uuidString).pestobackup")
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: backupFileURL)
        try await super.tearDown()
    }

    private func openBackupSettings(in app: XCUIApplication) {
        element(MobileAccessibilityID.settingsButton, in: app).tap()
        let backup = element(MobileAccessibilityID.backupSettingsButton, in: app)
        for _ in 0..<8 where !backup.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(backup.waitForExistence(timeout: timeout))
        backup.tap()
    }

    func test_whenPassphraseBackupIsCreated_thenEmptyLibraryRestoresClips() {
        let passphraseText = "correct-horse-battery"
        let runID = UUID().uuidString

        let appA = launch(environment: [
            "PESTO_UITEST_SESSION": "mobile-backup-a-\(runID)",
            "PESTO_UITEST_BACKUP_EXPORT_FILE": backupFileURL.path
        ])
        waitForSeededClips(in: appA)
        openBackupSettings(in: appA)

        element(MobileAccessibilityID.backUpNowButton, in: appA).tap()
        let passphrase = element(MobileAccessibilityID.backupPassphraseField, in: appA)
        let confirm = element(MobileAccessibilityID.backupConfirmField, in: appA)
        XCTAssertTrue(passphrase.waitForExistence(timeout: timeout))
        passphrase.tap()
        passphrase.typeText(passphraseText)
        confirm.tap()
        confirm.typeText(passphraseText)

        let start = element(MobileAccessibilityID.backupStartButton, in: appA)
        XCTAssertTrue(start.isEnabled)
        start.tap()

        XCTAssertTrue(
            waitForCondition(timeout: 30) {
                FileManager.default.fileExists(atPath: self.backupFileURL.path)
            },
            "encrypted .pestobackup file is exported"
        )
        appA.terminate()

        let appB = launch(environment: [
            "PESTO_UITEST_SESSION": "mobile-backup-b-\(runID)",
            "PESTO_UITEST_SEED": "empty",
            "PESTO_UITEST_BACKUP_FILE": backupFileURL.path
        ])
        openBackupSettings(in: appB)

        let restore = element(MobileAccessibilityID.restoreBackupButton, in: appB)
        XCTAssertTrue(restore.waitForExistence(timeout: timeout))
        restore.tap()

        let passphraseField = appB.secureTextFields.firstMatch
        let plainField = appB.textFields.firstMatch
        if passphraseField.waitForExistence(timeout: 5) {
            passphraseField.tap()
            passphraseField.typeText(passphraseText)
        } else if plainField.waitForExistence(timeout: 5) {
            plainField.tap()
            plainField.typeText(passphraseText)
        }

        let open = appB.buttons["Open"].firstMatch
        if open.waitForExistence(timeout: 5) { open.tap() }

        let confirmRestore = appB.buttons["Restore"].firstMatch
        XCTAssertTrue(confirmRestore.waitForExistence(timeout: 15))
        confirmRestore.tap()

        let done = appB.buttons["Done"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 15))
        done.tap()

        if appB.buttons["Done"].firstMatch.exists { appB.buttons["Done"].firstMatch.tap() }

        XCTAssertTrue(
            card(containing: "Packing list", in: appB).waitForExistence(timeout: timeout),
            "empty library restores clips from encrypted backup"
        )
    }
}
