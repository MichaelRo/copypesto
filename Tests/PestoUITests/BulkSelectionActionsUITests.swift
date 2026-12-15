// SPDX-License-Identifier: MIT
import XCTest

final class BulkSelectionActionsUITests: PestoUITestCase {
    func test_whenSeveralCardsAreSelected_thenPinSelectedPinsAllAndUndoReverts() {
        launch()
        showOverlay()

        let first = card(containing: "Quarterly report draft")
        XCTAssertTrue(first.waitUntilExists(timeout: 15))

        overlay.typeKey(" ", modifierFlags: [])
        overlay.typeKey(XCUIKeyboardKey.rightArrow, modifierFlags: [])
        overlay.typeKey(" ", modifierFlags: [])

        let pinSelected = element(AccessibilityID.pinSelectedButton)
        XCTAssertTrue(pinSelected.waitUntilExists(timeout: 5))
        capture("bulk-selection-bar")
        let pinnedPredicate = NSPredicate(format: "value CONTAINS[c] 'pinned'")
        let beforePinned = cards.matching(pinnedPredicate).count

        pinSelected.click()
        XCTAssertTrue(
            waitForCondition(timeout: 5) { self.cards.matching(pinnedPredicate).count != beforePinned },
            "Pin Selected changes pinned state of selected cards"
        )

        overlay.typeKey("z", modifierFlags: .command)
        XCTAssertTrue(
            waitForCondition(timeout: 5) { self.cards.matching(pinnedPredicate).count == beforePinned },
            "⌘Z unpins both cards in one step"
        )
    }

    func test_whenSelectAllAndDeleteSelectedAreUsed_thenUndoRestoresHistory() {
        launch()
        showOverlay()

        XCTAssertTrue(cards.firstMatch.waitUntilExists(timeout: 15))
        let total = cards.count
        XCTAssertGreaterThan(total, 1)

        overlay.typeKey("a", modifierFlags: .command)
        let deleteSelected = element(AccessibilityID.deleteSelectedButton)
        XCTAssertTrue(deleteSelected.waitUntilExists(timeout: 5))
        deleteSelected.click()

        let confirm = overlay.buttons["Delete"].firstMatch
        if confirm.waitUntilExists(timeout: 2) { confirm.click() }

        XCTAssertTrue(
            waitForCondition(timeout: 5) { !self.cards.firstMatch.exists },
            "Delete Selected empties the shelf"
        )

        overlay.typeKey("z", modifierFlags: .command)
        XCTAssertTrue(
            waitForCondition(timeout: 5) { self.cards.count == total },
            "⌘Z restores all deleted clips"
        )
    }
}
