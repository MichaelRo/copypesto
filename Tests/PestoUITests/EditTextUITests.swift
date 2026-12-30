// SPDX-License-Identifier: MIT
import XCTest

/// ADR 0016: Edit Text from the card's menu opens the Clip window; the text is saved when the window closes
/// (Esc, the close button) or on ⌘S, and ⌘Z on the shelf brings the old text back.
final class EditTextUITests: PestoUITestCase {
    private var editWindow: XCUIElement {
        app.windows.matching(identifier: AccessibilityID.textEditWindow).firstMatch
    }

    private func openEditor(for text: String) {
        launch()
        copyToClipboard(text)
        showOverlay()
        let target = card(containing: text)
        XCTAssertTrue(target.waitForExistence(timeout: 10), "the copied clip is not on the shelf")
        target.rightClick()
        let item = app.menuItems["Edit"]
        XCTAssertTrue(item.waitForExistence(timeout: 5), "the card's menu has no Edit")
        item.click()
        XCTAssertTrue(editWindow.waitForExistence(timeout: 10), "the Edit Text window did not open")
    }

    private func replaceText(with text: String) {
        let editor = editWindow.descendants(matching: .any).matching(identifier: AccessibilityID.textEditor).firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 5), "no text view in the editor")
        editor.click()
        editor.typeKey("a", modifierFlags: .command)
        editor.typeText(text)
    }

    func test_editingFromTheMenu_thenEscapeKeepsTheEdit_andCommandZRestoresIt() {
        let original = "Meet at the north gate"
        let edited = "Meet at the south gate"
        openEditor(for: original)
        XCTAssertTrue(overlay.exists, "the shelf stays open behind the Clip window (ADR 0016)")

        replaceText(with: edited)
        capture("edit-text-window")
        editWindow.typeKey(.escape, modifierFlags: [])
        waitForNonExistence(editWindow, timeout: 5, "Esc should save and close the Clip window")

        showOverlay()
        XCTAssertTrue(card(containing: edited).waitForExistence(timeout: 10), "the card does not show the new text")
        XCTAssertEqual(cardCount(containing: original), 0, "the old text is still on a card")

        overlay.typeKey("z", modifierFlags: .command)
        XCTAssertTrue(card(containing: original).waitForExistence(timeout: 5), "⌘Z did not restore the old text")
        XCTAssertEqual(cardCount(containing: edited), 0, "the edited text stayed after ⌘Z")
    }

    func test_commandS_savesAndKeepsTheWindowOpen() {
        let original = "Bring the basil seedlings"
        let edited = "Bring the basil seedlings and pots"
        openEditor(for: original)

        replaceText(with: edited)
        editWindow.typeKey("s", modifierFlags: .command)
        XCTAssertTrue(card(containing: edited).waitForExistence(timeout: 10), "⌘S did not save the text")
        XCTAssertTrue(editWindow.exists, "⌘S should keep the Clip window open")
    }

    func test_closeButton_keepsTheEdit() {
        let original = "Close button keeps this"
        let edited = "Close button kept the edit"
        openEditor(for: original)

        replaceText(with: edited)
        editWindow.buttons[XCUIIdentifierCloseWindow].click()
        waitForNonExistence(editWindow, timeout: 5, "the close button should save and close")

        showOverlay()
        XCTAssertTrue(card(containing: edited).waitUntilExists(timeout: 10), "the close button lost the edit")
        XCTAssertEqual(cardCount(containing: original), 0, "the old text is still on a card")
    }

    func test_editingAShownSecret_requiresShowThenSavesResealedAndReclassified() {
        launch(defaults: ["hasOnboarded": "true", "uitestAuthenticationGranted": "true"])
        showOverlay()
        let masked = card(containing: "4242")
        XCTAssertTrue(masked.waitUntilExists(timeout: 10), "no masked secret card on the shelf")

        masked.rightClick()
        XCTAssertTrue(app.menuItems["Show"].waitUntilExists(timeout: 5))
        XCTAssertFalse(app.menuItems["Edit"].exists, "masked secret must not offer Edit")
        XCTAssertTrue(app.menuItems["Show Details"].exists, "masked secret should offer Show Details")
        app.menuItems["Show"].click()

        let shown = NSPredicate { _, _ in (masked.value as? String ?? "").contains("4242 4242 4242 4242") }
        wait(for: [XCTNSPredicateExpectation(predicate: shown, object: nil)], timeout: 5)

        masked.rightClick()
        let detailsItem = app.menuItems["Edit"]
        XCTAssertTrue(detailsItem.waitUntilExists(timeout: 5), "shown secret should offer Edit")
        detailsItem.click()
        XCTAssertTrue(editWindow.waitUntilExists(timeout: 10), "Edit Text window did not open")

        replaceText(with: "4111 1111 1111 1111")
        editWindow.typeKey(.escape, modifierFlags: [])
        waitForNonExistence(editWindow, timeout: 5, "Esc should save and close the Clip window")

        showOverlay()
        let updated = card(containing: "1111")
        XCTAssertTrue(updated.waitUntilExists(timeout: 10), "re-classified secret is missing")
        XCTAssertFalse((updated.value as? String ?? "").contains("4111 1111"), "edited secret stayed unmasked")
        XCTAssertEqual(cardCount(containing: "4242"), 0, "old secret remained")
    }

    func test_contentCoverWhileEditorOpen_coversTheWindowAndPreservesDraft() {
        openEditor(for: "Clip before cover")
        replaceText(with: "Draft kept across cover")
        let editor = editWindow.descendants(matching: .any).matching(identifier: AccessibilityID.textEditor).firstMatch

        send(.toggleHideContents)
        let covered = editWindow.descendants(matching: .any).matching(
            NSPredicate(
                format: "label CONTAINS 'Hidden while clip contents are covered' "
                    + "OR value CONTAINS 'Hidden while clip contents are covered'"
            )
        ).firstMatch
        XCTAssertTrue(covered.waitUntilExists(timeout: 5), "editor did not cover text")
        waitForNonExistence(editor, timeout: 5, "the whole Clip window is covered, the text too (ADR 0016)")

        send(.toggleHideContents)
        XCTAssertTrue(editor.waitUntilExists(timeout: 5), "editor did not uncover")
        XCTAssertEqual(editor.value as? String, "Draft kept across cover", "draft was lost during cover")
    }

    func test_editingFromFloatingWindow_keepsFloatingWindowOpenAndUpdatesCard() {
        launch()
        copyToClipboard("Float edit original")
        send(.togglePinnedWindow)
        let pinned = element(AccessibilityID.pinnedPanel)
        XCTAssertTrue(pinned.waitUntilExists(timeout: 10), "floating window did not open")
        let target = pinned.descendants(matching: .any).matching(
            NSPredicate(format: "identifier == %@ AND label CONTAINS %@", AccessibilityID.card, "Float edit original")
        ).firstMatch
        XCTAssertTrue(target.waitUntilExists(timeout: 10), "copied clip missing in floating window")

        target.rightClick()
        let item = app.menuItems["Edit"]
        XCTAssertTrue(item.waitUntilExists(timeout: 5))
        item.click()
        XCTAssertTrue(editWindow.waitUntilExists(timeout: 10), "Edit Text window did not open")
        XCTAssertTrue(pinned.exists, "floating window should remain open while editing")

        replaceText(with: "Float edit saved")
        editWindow.typeKey(.escape, modifierFlags: [])
        waitForNonExistence(editWindow, timeout: 5)

        XCTAssertTrue(pinned.exists, "floating window closed after saving")
        let updated = pinned.descendants(matching: .any).matching(
            NSPredicate(format: "identifier == %@ AND label CONTAINS %@", AccessibilityID.card, "Float edit saved")
        ).firstMatch
        XCTAssertTrue(updated.waitUntilExists(timeout: 10), "floating window card did not update")
    }

    func test_editingPlainTextIntoSecret_masksCardAndSurvivesRelaunch() {
        openEditor(for: "Plain text before secret")
        replaceText(with: "4111 2222 3333 4444")
        editWindow.typeKey(.escape, modifierFlags: [])
        waitForNonExistence(editWindow, timeout: 5)

        showOverlay()
        let masked = card(containing: "4444")
        XCTAssertTrue(masked.waitUntilExists(timeout: 10), "edited secret card missing")
        XCTAssertFalse((masked.value as? String ?? "").contains("4111 2222"), "secret must be masked")
        XCTAssertEqual(cardCount(containing: "Plain text before secret"), 0)

        relaunch()
        showOverlay()
        let afterRelaunch = card(containing: "4444")
        XCTAssertTrue(afterRelaunch.waitUntilExists(timeout: 10), "edited secret must persist across relaunch")
        XCTAssertFalse(
            (afterRelaunch.value as? String ?? "").contains("4111 2222"),
            "secret must stay masked after relaunch"
        )
    }
}
