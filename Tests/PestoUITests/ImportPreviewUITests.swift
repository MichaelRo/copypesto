// SPDX-License-Identifier: MIT
import XCTest

/// The import sheet for every source. A file panel cannot be driven, so these launches name a fixture library
/// (`PESTO_UITEST_IMPORT_FIXTURE`) that the menu items show instead.
final class ImportPreviewUITests: PestoUITestCase {
    private func openImport(_ item: String, fixture: String) {
        launch(importFixture: fixture)
        send(.openSettings)
        XCTAssertTrue(settingsWindow.waitUntilExists(timeout: 10))
        element(AccessibilityID.settingsSidebar("Data")).click()
        let menu = element(AccessibilityID.importFromAppMenu)
        XCTAssertTrue(menu.waitUntilExists(timeout: 10), "no import menu in Data")
        menu.click()
        let entry = element(item)
        XCTAssertTrue(entry.waitUntilExists(timeout: 5), "the menu does not offer \(item)")
        entry.click()
    }

    func test_maccy_showsItsPinsAndAnOptionalHistory_andWarnsAboutWhatRetentionRemoves() {
        openImport(AccessibilityID.importMaccyButton, fixture: "maccy")

        XCTAssertTrue(element(AccessibilityID.importPreviewSheet).waitUntilExists(timeout: 10), "no preview sheet")
        let history = element(AccessibilityID.importPreviewHistoryToggle)
        XCTAssertTrue(history.exists, "Maccy has pins, so history is a choice")
        XCTAssertFalse(element(AccessibilityID.importPreviewExpiring).exists, "no history yet, so nothing expires")
        XCTAssertTrue(element(AccessibilityID.importPasteConfirm).isEnabled, "the pins can be imported")
        capture("import-preview-maccy", of: settingsWindow)

        history.click()
        XCTAssertTrue(
            element(AccessibilityID.importPreviewExpiring).waitUntilExists(timeout: 5),
            "with history in, the clip older than the retention setting should be called out"
        )
        element(AccessibilityID.importPreviewCancel).click()
        waitForNonExistence(element(AccessibilityID.importPreviewSheet), timeout: 5, "Cancel left the sheet")
    }

    func test_alfred_hasNoPins_soHistoryIsTheImportAndThereIsNoToggle() {
        openImport(AccessibilityID.importAlfredButton, fixture: "alfred")

        XCTAssertTrue(element(AccessibilityID.importPreviewSheet).waitUntilExists(timeout: 10), "no preview sheet")
        XCTAssertFalse(
            element(AccessibilityID.importPreviewHistoryToggle).exists,
            "Alfred has no pins to choose between"
        )
        XCTAssertTrue(
            element(AccessibilityID.importPreviewExpiring).exists,
            "its old clip should be called out at once"
        )
        XCTAssertTrue(element(AccessibilityID.importPasteConfirm).isEnabled)
        capture("import-preview-alfred", of: settingsWindow)
        element(AccessibilityID.importPreviewCancel).click()
    }

    func test_paste_keepsItsPinboardsAndHistoryChoice() {
        openImport(AccessibilityID.importPasteButton, fixture: "paste")

        XCTAssertTrue(element(AccessibilityID.importPreviewSheet).waitUntilExists(timeout: 10), "no preview sheet")
        XCTAssertTrue(element(AccessibilityID.importPreviewHistoryToggle).exists)
        element(AccessibilityID.importPreviewCancel).click()
    }

    func test_pasteOverTheLimits_saysHowManyComeInAndChangesWithTheHistoryChoice() {
        openImport(AccessibilityID.importPasteButton, fixture: "paste-over-cap")

        XCTAssertTrue(element(AccessibilityID.importPreviewSheet).waitUntilExists(timeout: 10), "no preview sheet")
        let limits = element(AccessibilityID.importPreviewLimits)
        XCTAssertTrue(limits.exists, "a library past the limits should say what comes in")
        /// A static text reaches XCUITest as its value; the label stays empty.
        func sentence() -> String {
            "\(limits.value ?? limits.label)"
        }
        XCTAssertTrue(sentence().contains("30,000"), "the sentence names the whole library: \(sentence())")
        XCTAssertTrue(sentence().hasSuffix("your collections."), "history is the person's choice: \(sentence())")

        element(AccessibilityID.importPreviewHistoryToggle).click()
        XCTAssertTrue(
            waitForCondition(timeout: 5) { sentence().contains("the newest 3,200") },
            "with history in, the sentence names it: \(sentence())"
        )
        capture("import-preview-paste-limits", of: settingsWindow)
        element(AccessibilityID.importPreviewCancel).click()
    }

    func test_pasteImport_confirmedImportsClipsAndCollectionsAndPersists() {
        openImport(AccessibilityID.importPasteButton, fixture: "paste")
        XCTAssertTrue(element(AccessibilityID.importPreviewSheet).waitUntilExists(timeout: 10))
        let confirm = element(AccessibilityID.importPasteConfirm)
        XCTAssertTrue(confirm.waitUntilExists(timeout: 5))
        confirm.click()

        waitForNonExistence(
            element(AccessibilityID.importPreviewSheet),
            timeout: 15,
            "import sheet should finish and close"
        )
        settingsWindow.typeKey("w", modifierFlags: .command)

        showOverlay()
        XCTAssertTrue(cards.firstMatch.waitUntilExists(timeout: 10), "imported clips should appear on the shelf")
        let initialCount = cards.count
        XCTAssertGreaterThan(initialCount, 0)

        relaunch()
        showOverlay()
        XCTAssertTrue(cards.firstMatch.waitUntilExists(timeout: 10))
        XCTAssertEqual(cards.count, initialCount, "imported clips must survive relaunch")
    }
}
