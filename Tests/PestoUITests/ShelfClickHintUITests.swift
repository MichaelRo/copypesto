// SPDX-License-Identifier: MIT
import XCTest

final class ShelfClickHintUITests: PestoUITestCase {
    func test_aSingleClick_showsTheDoubleClickHint() {
        launch()
        showOverlay()

        cards.firstMatch.click()

        XCTAssertTrue(
            element(AccessibilityID.clickHint).waitUntilExists(timeout: 5),
            "a click that only selects did not say that a double-click pastes"
        )
    }

    func test_doubleClickDismissesHintAndPreventsReappearance() {
        launch()
        showOverlay()
        let first = cards.firstMatch
        XCTAssertTrue(first.waitUntilExists(timeout: 5))
        first.click()
        let hint = element(AccessibilityID.clickHint)
        XCTAssertTrue(hint.waitUntilExists(timeout: 5))

        first.doubleClick()
        waitForNonExistence(overlay, timeout: 5, "double click pastes and closes shelf")

        showOverlay()
        cards.firstMatch.click()
        waitForNonExistence(hint, timeout: 2, "once a person double-clicks, the hint should not come back")
    }
}
