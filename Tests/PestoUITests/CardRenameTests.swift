// SPDX-License-Identifier: MIT
import XCTest

/// Rename is local state on the card, started from its context menu or from VoiceOver's action. While renaming,
/// the active text field is exposed to accessibility so VoiceOver and XCUITest can reach it.
final class CardRenameTests: PestoUITestCase {
    private func startRename() {
        launch()
        showOverlay()
        let target = cards.firstMatch
        XCTAssertTrue(target.waitUntilExists(timeout: 10))
        target.rightClick()
        let addTitle = app.menuItems["Add Title"]
        XCTAssertTrue(addTitle.waitUntilExists(timeout: 5))
        addTitle.click()
        XCTAssertTrue(overlay.textFields.firstMatch.waitUntilExists(timeout: 5), "rename field missing from AX tree")
    }

    private func cardsTitled(_ title: String) -> XCUIElementQuery {
        cards.matching(NSPredicate(format: "value CONTAINS %@", title))
    }

    func test_renamingFromTheContextMenu_showsTheTitleOnTheCard() {
        startRename()

        waitForAutoFillToSettle()
        app.typeText("Quarterly figures\r")

        let renamed = cardsTitled("Quarterly figures").firstMatch
        XCTAssertTrue(renamed.waitUntilExists(timeout: 5), "no new title")
        capture("card-renamed")
        renamed.rightClick()
        XCTAssertTrue(app.menuItems["Rename"].waitUntilExists(timeout: 3), "titled card should offer Rename")
    }

    func test_escapeLeavesTheTitleAlone() {
        startRename()

        waitForAutoFillToSettle()
        app.typeText("Never saved")
        app.typeKey(.escape, modifierFlags: [])
        waitForNonExistence(overlay.textFields.firstMatch, timeout: 5, "Escape should close the rename field")

        XCTAssertEqual(cardsTitled("Never saved").count, 0, "a title was saved that Escape should have dropped")
        XCTAssertTrue(overlay.exists, "Escape closed the shelf instead of only the title field")
    }

    func test_commandK_opensTheFocusedCardsMenu_andRenameWorksFromTheKeyboard() {
        launch()
        showOverlay()
        XCTAssertTrue(cards.firstMatch.waitUntilExists(timeout: 10))

        app.typeKey("k", modifierFlags: .command)
        let rename = app.menuItems["Add Title"]
        XCTAssertTrue(rename.waitUntilExists(timeout: 5), "⌘K did not open the card's menu")
        capture("card-actions-from-keyboard")
        rename.click()
        RunLoop.current.run(until: Date().addingTimeInterval(0.6))
        waitForAutoFillToSettle()
        app.typeText("From the keyboard\r")

        XCTAssertTrue(cardsTitled("From the keyboard").firstMatch.waitUntilExists(timeout: 5), "no new title")
    }
}
