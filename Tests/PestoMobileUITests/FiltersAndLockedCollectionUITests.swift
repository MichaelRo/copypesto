// SPDX-License-Identifier: MIT
import XCTest

@MainActor
final class FiltersAndLockedCollectionUITests: MobileUITestCase {
    func test_whenUsingCustomDateRangeAndSensitiveFilter_thenResultsUpdateAndClear() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "compact chip-row filter strip")
        let app = launch()
        XCTAssertTrue(card(containing: "Packing list", in: app).waitForExistence(timeout: timeout))

        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: timeout))
        field.tap()
        app.submitSearch(in: field)

        let whenChip = element(MobileAccessibilityID.whenChip, in: app)
        XCTAssertTrue(whenChip.waitForExistence(timeout: timeout))
        let y = whenChip.frame.midY
        let dragStart = app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: app.frame.width * 0.85, dy: y))
        let dragEnd = app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: app.frame.width * 0.15, dy: y))
        for _ in 0..<6 where whenChip.frame.maxX > app.frame.maxX - 8 || whenChip.frame.minX < 0 {
            dragStart.press(forDuration: 0.15, thenDragTo: dragEnd)
        }
        whenChip.tap()

        let customRangeItem = app.buttons["Custom Date Range\u{2026}"].firstMatch
        XCTAssertTrue(customRangeItem.waitForExistence(timeout: timeout))
        customRangeItem.tap()

        let sheet = element(MobileAccessibilityID.customDateRangeSheet, in: app)
        XCTAssertTrue(sheet.waitForExistence(timeout: timeout))
        let apply = element(MobileAccessibilityID.customDateApplyButton, in: app)
        XCTAssertTrue(apply.waitForExistence(timeout: timeout))
        apply.tap()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: timeout))

        whenChip.tap()
        XCTAssertTrue(customRangeItem.waitForExistence(timeout: timeout))
        customRangeItem.tap()
        XCTAssertTrue(sheet.waitForExistence(timeout: timeout))
        let clear = element(MobileAccessibilityID.customDateClearButton, in: app)
        XCTAssertTrue(clear.waitForExistence(timeout: timeout))
        clear.tap()
        XCTAssertTrue(sheet.waitForNonExistence(timeout: timeout))

        let sensitive = element(MobileAccessibilityID.sensitiveChip, in: app)
        XCTAssertTrue(sensitive.waitForExistence(timeout: timeout), "Sensitive chip missing")
        for _ in 0..<6 where sensitive.frame.maxX > app.frame.maxX - 8 || sensitive.frame.minX < 0 {
            dragStart.press(forDuration: 0.15, thenDragTo: dragEnd)
        }
        waitForSeededClips(in: app)
        let allCount = cards(in: app).count
        sensitive.tap()
        XCTAssertTrue(
            cards(in: app).matching(NSPredicate(format: "label CONTAINS 'sensitive' OR label CONTAINS 'hidden'"))
                .firstMatch.waitForExistence(timeout: timeout),
            "Sensitive filter should show sensitive clips"
        )
        XCTAssertLessThan(cards(in: app).count, allCount, "Sensitive filter should narrow the grid")
        sensitive.tap()
        XCTAssertTrue(card(containing: "Packing list", in: app).waitForExistence(timeout: timeout))
    }

    private func collectionTarget(_ name: String, in app: XCUIApplication) -> XCUIElement {
        if UIDevice.current.userInterfaceIdiom == .pad {
            let sidebar = element(MobileAccessibilityID.sidebar, in: app)
            XCTAssertTrue(sidebar.waitForExistence(timeout: timeout))
            return sidebar.staticTexts[name].firstMatch
        }
        return element(MobileAccessibilityID.chipRow, in: app).buttons[name]
    }

    func test_whenCollectionIsLockedWithRefusedAuth_thenStaysLocked() {
        if UIDevice.current.userInterfaceIdiom == .pad {
            XCUIDevice.shared.orientation = .landscapeLeft
            addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
        }
        let app = launch(environment: ["PESTO_UITEST_DEFAULT_uitestAuthenticationGranted": "false"])
        XCTAssertTrue(card(containing: "Packing list", in: app).waitForExistence(timeout: timeout))

        app.buttons["New Collection"].firstMatch.tap()
        let name = element(MobileAccessibilityID.collectionNameField, in: app)
        XCTAssertTrue(name.waitForExistence(timeout: timeout))
        name.typeText("Vault")
        element(MobileAccessibilityID.saveCollectionButton, in: app).tap()

        let vaultChip = collectionTarget("Vault", in: app)
        XCTAssertTrue(vaultChip.waitForExistence(timeout: timeout))
        chooseContextMenuItem("Lock Collection", on: vaultChip, in: app)
        _ = vaultChip.waitForExistence(timeout: timeout)
        vaultChip.tap()

        let unlockButton = app.buttons["Unlock"].firstMatch
        if !unlockButton.waitForExistence(timeout: 3) {
            vaultChip.tap()
        }
        XCTAssertTrue(unlockButton.waitForExistence(timeout: timeout))
        unlockButton.tap()
        XCTAssertTrue(unlockButton.exists, "refused authentication keeps collection locked")
    }

    func test_whenCollectionIsLockedWithGrantedAuth_thenUnlockRevealsIt() {
        if UIDevice.current.userInterfaceIdiom == .pad {
            XCUIDevice.shared.orientation = .landscapeLeft
            addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
        }
        let app = launch(environment: ["PESTO_UITEST_DEFAULT_uitestAuthenticationGranted": "true"])
        XCTAssertTrue(card(containing: "Packing list", in: app).waitForExistence(timeout: timeout))

        app.buttons["New Collection"].firstMatch.tap()
        let name = element(MobileAccessibilityID.collectionNameField, in: app)
        XCTAssertTrue(name.waitForExistence(timeout: timeout))
        name.typeText("Vault")
        element(MobileAccessibilityID.saveCollectionButton, in: app).tap()

        let vaultChip = collectionTarget("Vault", in: app)
        XCTAssertTrue(vaultChip.waitForExistence(timeout: timeout))
        chooseContextMenuItem("Lock Collection", on: vaultChip, in: app)
        _ = vaultChip.waitForExistence(timeout: timeout)
        vaultChip.tap()

        let unlockButton = app.buttons["Unlock"].firstMatch
        if !unlockButton.waitForExistence(timeout: 3) {
            vaultChip.tap()
        }
        XCTAssertTrue(unlockButton.waitForExistence(timeout: timeout))
        unlockButton.tap()
        XCTAssertTrue(unlockButton.waitForNonExistence(timeout: timeout))
    }

    func test_whenCreatingNewSnippetFromPlusMenu_thenTitleAndBodySave() {
        let app = launch()
        XCTAssertTrue(card(containing: "Packing list", in: app).waitForExistence(timeout: timeout))

        let plus = element(MobileAccessibilityID.newNoteButton, in: app)
        XCTAssertTrue(plus.waitForExistence(timeout: timeout))
        plus.press(forDuration: 0.8)
        let newSnippet = app.buttons["New Snippet"].firstMatch
        XCTAssertTrue(newSnippet.waitForExistence(timeout: timeout))
        newSnippet.tap()

        let titleField = element(MobileAccessibilityID.snippetTitleField, in: app)
        XCTAssertTrue(titleField.waitForExistence(timeout: timeout))
        titleField.tap()
        titleField.typeText("Standup Note")

        let bodyEditor = element(MobileAccessibilityID.snippetBodyEditor, in: app)
        XCTAssertTrue(bodyEditor.waitForExistence(timeout: timeout))
        bodyEditor.tap()
        bodyEditor.typeText("Yesterday: {{input:Done}}")

        element(MobileAccessibilityID.snippetSaveButton, in: app).tap()
        XCTAssertTrue(element(MobileAccessibilityID.snippetEditor, in: app).waitForNonExistence(timeout: timeout))
        let saved = cards(in: app).matching(NSPredicate(
            format: "label CONTAINS %@ OR label CONTAINS %@", "Standup Note", "Yesterday"
        )).firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: timeout))
    }
}
