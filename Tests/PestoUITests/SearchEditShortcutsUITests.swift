// SPDX-License-Identifier: MIT
import XCTest

final class SearchEditShortcutsUITests: PestoUITestCase {
    private func assertFieldValue(
        _ field: XCUIElement,
        equals expected: String,
        file: StaticString = #filePath,
        line: UInt = #line
    ) {
        let deadline = Date.now.addingTimeInterval(2)
        while (field.value as? String ?? "") != expected, Date.now < deadline {
            RunLoop.current.run(until: Date.now.addingTimeInterval(0.05))
        }
        XCTAssertEqual(field.value as? String ?? "", expected, file: file, line: line)
    }

    func test_whenUsingTextEditShortcutsInSearchField_thenTextUpdatesWithoutClobberingShelf() {
        launch()
        showOverlay()

        element(AccessibilityID.searchButton).click()
        let field = element(AccessibilityID.searchField)
        XCTAssertTrue(field.waitUntilExists(timeout: 5), "search field did not appear")
        field.click()
        field.typeText("hello world pesto")
        XCTAssertTrue(overlay.exists, "overlay closed after typeText")
        assertFieldValue(field, equals: "hello world pesto")

        // ⌥← moves back one word ("pesto"), ⌥⌫ deletes "world "
        // One hold of ⌥ for both: two quick taps of it open whatever another app put on a double tap, over the shelf.
        XCUIElement.perform(withKeyModifiers: .option) {
            // Named again here: with no flags, XCTest sends the key without the ⌥ that is held.
            overlay.typeKey(.leftArrow, modifierFlags: .option)
            overlay.typeKey(.delete, modifierFlags: .option)
        }
        assertFieldValue(field, equals: "hello pesto")
        XCTAssertTrue(overlay.exists, "shelf closed during ⌥← / ⌥⌫")

        // ⌘← moves to start, → moves one char, ← moves back
        overlay.typeKey(.leftArrow, modifierFlags: .command)
        overlay.typeKey(.rightArrow, modifierFlags: [])
        overlay.typeKey(.leftArrow, modifierFlags: [])

        // ⌘→ moves to end, ⌥→ stays at end
        overlay.typeKey(.rightArrow, modifierFlags: .command)
        overlay.typeKey(.rightArrow, modifierFlags: .option)

        // Select all, ⌘X cuts, ⌘V pastes back
        overlay.typeKey("a", modifierFlags: .command)
        overlay.typeKey("x", modifierFlags: .command)
        assertFieldValue(field, equals: "")
        XCTAssertTrue(overlay.exists, "shelf closed on ⌘X")

        overlay.typeKey("v", modifierFlags: .command)
        assertFieldValue(field, equals: "hello pesto")
        XCTAssertTrue(overlay.exists, "shelf closed on ⌘V")

        // ⌘⌫ deletes to line start
        overlay.typeKey(.delete, modifierFlags: .command)
        assertFieldValue(field, equals: "")
        XCTAssertTrue(overlay.exists, "shelf closed on ⌘⌫")
    }
}
