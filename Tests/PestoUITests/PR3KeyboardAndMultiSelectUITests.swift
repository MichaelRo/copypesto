// SPDX-License-Identifier: MIT
import XCTest

final class PR3KeyboardAndMultiSelectUITests: PestoUITestCase {
    func test_whenCommandFAndImmediateTyping_thenZeroCharactersAreDropped() {
        launch()
        showOverlay()
        XCTAssertTrue(cards.firstMatch.waitUntilExists(timeout: 10))

        overlay.typeKey("f", modifierFlags: .command)
        waitForAutoFillToSettle()
        app.typeText("IMPATIENT")

        let field = element(AccessibilityID.searchField)
        XCTAssertTrue(field.waitUntilExists(timeout: 5), "⌘F must open the search field")
        XCTAssertTrue(
            waitForCondition(timeout: 5) { (field.value as? String) == "IMPATIENT" },
            "Immediate typing after ⌘F must keep all characters; got '\(field.value as? String ?? "<nil>")'"
        )
    }

    func test_whenCommandAInEmptySearchField_thenClipsAreNotSelected() {
        launch()
        showOverlay()
        XCTAssertTrue(cards.firstMatch.waitUntilExists(timeout: 10))

        overlay.typeKey("f", modifierFlags: .command)
        let field = element(AccessibilityID.searchField)
        XCTAssertTrue(field.waitUntilExists(timeout: 5))

        field.typeKey("a", modifierFlags: .command)
        field.typeKey("a", modifierFlags: .command)
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))

        XCTAssertFalse(
            element(AccessibilityID.deleteSelectedButton).exists,
            "⌘A in an empty search field must be a safe no-op and never select all clips"
        )
    }

    func test_whenMultiSelectingAcrossSearch_thenOptionReturnAndClickAddWithoutLosingSelection() {
        launch()
        showOverlay()
        XCTAssertTrue(cards.firstMatch.waitUntilExists(timeout: 15))

        // Select card 1 (newest) before opening search.
        overlay.typeKey(" ", modifierFlags: [])

        // Open search: the selection bar must appear while searching even with 1 clip selected.
        overlay.typeKey("f", modifierFlags: .command)
        let field = element(AccessibilityID.searchField)
        XCTAssertTrue(field.waitUntilExists(timeout: 5))
        XCTAssertTrue(
            overlay.staticTexts["1 clip selected"].waitUntilExists(timeout: 5),
            "Selection action bar must appear while searching with 1 clip selected"
        )

        field.typeText("Thursday")
        XCTAssertTrue(card(containing: "Team lunch is at 12:30 on Thursday").waitUntilExists(timeout: 5))

        // ⌥Return toggles the focused search result into the active selection without leaving search.
        overlay.typeKey(.return, modifierFlags: .option)
        XCTAssertTrue(
            overlay.staticTexts["2 clips selected"].waitUntilExists(timeout: 5),
            "⌥Return in search must add the focused result to the selection"
        )
        XCTAssertEqual(field.value as? String, "Thursday", "⌥Return must not alter the search field")

        // Escape exits search and preserves the selection.
        overlay.typeKey(.escape, modifierFlags: [])
        waitForNonExistence(field, timeout: 5, "Escape closes search")
        XCTAssertTrue(
            overlay.staticTexts["2 clips selected"].waitUntilExists(timeout: 5),
            "Exiting search with Escape must keep the accumulated multi-selection"
        )

        // Clicking an unselected card while a selection is active toggles it into the selection (MS-1).
        let emailCard = card(containing: "hello@example.com")
        XCTAssertTrue(emailCard.waitUntilExists(timeout: 5))
        emailCard.click()
        XCTAssertTrue(
            overlay.staticTexts["3 clips selected"].waitUntilExists(timeout: 5),
            "Clicking an unselected card with an active selection must toggle it into the selection"
        )
    }
}
