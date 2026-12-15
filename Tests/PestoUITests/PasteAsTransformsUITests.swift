// SPDX-License-Identifier: MIT
import XCTest

final class PasteAsTransformsUITests: PestoUITestCase {
    func test_whenPasteAsTransformIsChosen_thenTransformedTextIsPasted() {
        launch()
        showOverlay()

        let target = card(containing: "Quarterly report draft")
        XCTAssertTrue(target.waitUntilExists(timeout: 15))
        target.rightClick()

        let pasteAs = app.menuItems["Paste As\u{2026}"].firstMatch
        XCTAssertTrue(pasteAs.waitUntilExists(timeout: 5), "context menu offers Paste As")
        pasteAs.hover()

        let upper = app.menuItems["UPPERCASE"].firstMatch
        XCTAssertTrue(upper.waitUntilExists(timeout: 5))
        upper.click()

        XCTAssertTrue(
            waitForPaste(count: 1, timeout: 5).first?.contains("QUARTERLY REPORT DRAFT") == true,
            "UPPERCASE transform pastes uppercased text"
        )
    }

    func test_whenPasteAsPlainTextIsChosen_thenLinkOrTextPastesAndClosesShelf() {
        launch()
        showOverlay()

        let target = card(containing: "Quarterly report draft")
        XCTAssertTrue(target.waitUntilExists(timeout: 15))
        target.rightClick()

        let plain = app.menuItems["Paste as Plain Text"].firstMatch
        XCTAssertTrue(plain.waitUntilExists(timeout: 5))
        plain.click()

        XCTAssertTrue(
            waitForPaste(count: 1, timeout: 5).first?.contains("Quarterly report draft") == true,
            "Paste as Plain Text writes the plain text"
        )
        waitForNonExistence(overlay, timeout: 5, "pasting closes the shelf")
    }
}
