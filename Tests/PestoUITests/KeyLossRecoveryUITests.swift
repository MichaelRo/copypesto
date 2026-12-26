// SPDX-License-Identifier: MIT
import XCTest

/// The lost-key alert and its restore window (`PESTO_UITEST_KEYLOSS`): the real flow needs a missing Keychain key and a
/// file
/// panel, so a UI launch shows the alert once launch is over and finds a fixture backup (passphrase "fixture
/// passphrase", one
/// clip). The empty seed makes the restored history exactly that clip.
final class KeyLossRecoveryUITests: PestoUITestCase {
    private let passphrase = "fixture passphrase"
    private var restoreFromBackup: XCUIElement {
        app.buttons["Restore from Backup\u{2026}"]
    }

    private func openRestoreWindow() {
        XCTAssertTrue(restoreFromBackup.waitUntilExists(timeout: 30), "the lost-key alert did not appear")
        capture("key-loss-alert", of: app.dialogs.firstMatch)
        clickIgnoringInterruptions(restoreFromBackup)
        XCTAssertTrue(app.buttons["Choose Backup\u{2026}"].waitUntilExists(timeout: 10), "no restore window")
        capture("key-loss-restore-window")
        app.buttons["Choose Backup\u{2026}"].click()
    }

    private func open(with secret: String) {
        let field = app.secureTextFields["Passphrase"]
        XCTAssertTrue(field.waitUntilExists(timeout: 5))
        field.click()
        field.typeText(secret)
        app.buttons["Open"].click()
    }

    /// The window's title bar says "Restore from Backup"; the same words as a heading under it said it twice.
    func test_theRestoreWindow_namesItselfOnce() {
        launch(seed: "empty", keyLoss: true)
        openRestoreWindow()

        XCTAssertTrue(app.windows["Restore from Backup"].waitUntilExists(timeout: 10), "the window has no title")
        let headings = app.staticTexts.matching(NSPredicate(
            format: "label == 'Restore from Backup' OR value == 'Restore from Backup'"
        ))
        XCTAssertEqual(headings.count, 1, "the title bar and a heading both say Restore from Backup")
    }

    func test_theRestoreWindow_takesTypingWithoutAClick_andReturnOpens() {
        launch(seed: "empty", keyLoss: true)
        openRestoreWindow()
        XCTAssertTrue(app.secureTextFields["Passphrase"].waitUntilExists(timeout: 5))

        app.typeText(passphrase + "\r")

        XCTAssertTrue(app.buttons["Restore"].waitUntilExists(timeout: 20), "typing did not reach the passphrase field")
    }

    func test_aWrongPassphrase_changesNothing_andCloseBringsTheAlertBack() {
        launch(seed: "empty", keyLoss: true)
        openRestoreWindow()

        open(with: "not the passphrase")

        if !app.buttons["Back"].waitUntilExists(timeout: 10) { dumpState("after-open") }
        XCTAssertTrue(app.buttons["Back"].exists, "a wrong passphrase showed no error")
        capture("key-loss-wrong-passphrase")
        app.buttons["Close"].click()
        XCTAssertTrue(restoreFromBackup.waitUntilExists(timeout: 10), "the alert did not come back")
    }

    func test_cancellingAtThePreview_changesNothing_andTheAlertComesBack() {
        launch(seed: "empty", keyLoss: true)
        openRestoreWindow()

        open(with: passphrase)

        XCTAssertTrue(app.buttons["Restore"].waitUntilExists(timeout: 20), "the preview did not open")
        capture("key-loss-preview")
        // The sheet's texts reach XCUITest as `value`, not `label`.
        let warning = app.staticTexts.matching(NSPredicate(
            format: "value CONTAINS 'Restoring replaces it with this backup' OR label CONTAINS 'Restoring replaces it'"
        )).firstMatch
        XCTAssertTrue(
            warning.waitUntilExists(timeout: 10),
            "the preview should say that restoring replaces the current history"
        )
        XCTAssertTrue(
            "\(warning.value ?? "")".contains("Your current history cannot be opened on this Mac"),
            "the preview says: \(warning.value ?? warning.label)"
        )
        app.buttons["Cancel"].click()
        XCTAssertTrue(restoreFromBackup.waitUntilExists(timeout: 10), "the alert did not come back")
    }

    func test_restoring_replacesTheHistoryWithTheBackup_andLaunchContinues() {
        launch(seed: "empty", keyLoss: true)
        openRestoreWindow()
        open(with: passphrase)
        XCTAssertTrue(app.buttons["Restore"].waitUntilExists(timeout: 10))

        app.buttons["Restore"].click()

        XCTAssertTrue(app.buttons["Done"].waitUntilExists(timeout: 20), "the restore did not finish")
        app.buttons["Done"].click()
        waitUntilReady(timeout: 60)
        showOverlay()
        XCTAssertEqual(cards.count, 1, "the history should be the backup's one clip")
        XCTAssertTrue(card(containing: "Restored from the fixture backup").exists)
    }

    func test_startFresh_clearsUnreadableHistoryAndContinuesLaunch() {
        launch(seed: "empty", keyLoss: true)
        let startEmpty = app.buttons["Start With Empty History"].firstMatch
        XCTAssertTrue(startEmpty.waitUntilExists(timeout: 30), "Start With Empty History button missing on alert")
        clickIgnoringInterruptions(startEmpty)

        waitUntilReady(timeout: 60)
        showOverlay(expectingCards: false)
        XCTAssertTrue(overlay.exists, "Start With Empty History should complete launch and allow opening the shelf")
        XCTAssertEqual(cards.count, 0, "fresh store starts empty")
    }
}
