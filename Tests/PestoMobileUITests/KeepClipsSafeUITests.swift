// SPDX-License-Identifier: MIT
import XCTest

/// Keeping clips through a new phone or a deleted app: the ways out of a history no key opens, the one-time reminder,
/// and the line in the Backup settings.
@MainActor
final class KeepClipsSafeUITests: MobileUITestCase {
    private func launchWithoutKey() -> XCUIApplication {
        let app = launch(environment: ["PESTO_UITEST_KEYLOSS": "1", "PESTO_UITEST_SEED": "empty"])
        XCTAssertTrue(element(MobileAccessibilityID.keyRecoveryRestore, in: app).waitForExistence(timeout: timeout))
        return app
    }

    func test_whenTheKeyIsGone_thenABackupIsRestoredFromThatScreen() {
        let app = launchWithoutKey()
        capture("safe-recovery")
        element(MobileAccessibilityID.keyRecoveryRestore, in: app).tap()

        let passphrase = app.secureTextFields.firstMatch
        XCTAssertTrue(passphrase.waitForExistence(timeout: timeout))
        passphrase.tap()
        passphrase.typeText("fixture passphrase")
        app.buttons["Open"].firstMatch.tap()
        let restore = app.buttons["Restore"].firstMatch
        XCTAssertTrue(restore.waitForExistence(timeout: 15))
        capture("safe-recovery-preview")
        restore.tap()

        let done = app.buttons["Done"].firstMatch
        XCTAssertTrue(done.waitForExistence(timeout: 15))
        done.tap()
        XCTAssertTrue(card(containing: "Restored from the fixture", in: app).waitForExistence(timeout: timeout))
    }

    func test_whenTheKeyIsGone_thenSyncOpensOnlyAfterTheQuestion() {
        let app = launchWithoutKey()
        element(MobileAccessibilityID.keyRecoverySync, in: app).tap()
        let confirm = app.buttons["Remove and Set Up Sync"].firstMatch
        XCTAssertTrue(confirm.waitForExistence(timeout: timeout))
        capture("safe-recovery-sync")
        confirm.tap()
        XCTAssertTrue(element(MobileAccessibilityID.syncTurnOnButton, in: app).waitForExistence(timeout: timeout))
    }

    func test_whenClipsHaveNoCopy_thenTheReminderOpensBackup() {
        let app = launch(environment: ["PESTO_UITEST_DEFAULT_uitestShowsClipsAtRisk": "true"])
        waitForSeededClips(in: app)
        XCTAssertTrue(element(MobileAccessibilityID.clipsAtRisk, in: app).waitForExistence(timeout: timeout))
        capture("safe-reminder")
        element(MobileAccessibilityID.clipsAtRiskBackup, in: app).tap()
        XCTAssertTrue(element(MobileAccessibilityID.backUpNowButton, in: app).waitForExistence(timeout: timeout))
        capture("safe-backup-settings")
    }

    func test_whenTheReminderIsClosed_thenItGoes() {
        let app = launch(environment: ["PESTO_UITEST_DEFAULT_uitestShowsClipsAtRisk": "true"])
        waitForSeededClips(in: app)
        let dismiss = element(MobileAccessibilityID.clipsAtRiskDismiss, in: app)
        XCTAssertTrue(dismiss.waitForExistence(timeout: timeout))
        dismiss.tap()
        waitForNonExistence(element(MobileAccessibilityID.clipsAtRisk, in: app), timeout: 3)
    }
}
