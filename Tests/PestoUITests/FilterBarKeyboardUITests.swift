// SPDX-License-Identifier: MIT
import XCTest

final class FilterBarKeyboardUITests: PestoUITestCase {
    private func openSearchAndFilterBar() {
        launch()
        showOverlay()
        element(AccessibilityID.searchButton).click()
        XCTAssertTrue(element(AccessibilityID.searchField).waitUntilExists(timeout: 5))
    }

    func test_whenWalkingFilterBarWithTabAndUsingMenus_thenFiltersApplyAndClear() {
        openSearchAndFilterBar()
        let initialCount = cards.count
        XCTAssertGreaterThan(initialCount, 0)

        // Tab walks from search field across filter chips
        for _ in 0..<5 {
            overlay.typeKey(.tab, modifierFlags: [])
        }
        XCTAssertTrue(overlay.exists, "Tab walk across filter chips should keep shelf open")

        // Open Format menu via filter chip, pick an item with arrow + Return, then clear with Any Format
        let formatChip = element(AccessibilityID.filterChip("Filter by format"))
        XCTAssertTrue(formatChip.waitUntilExists(timeout: 5), "Format chip missing")
        formatChip.click()
        let formatMenu = app.menus.firstMatch
        XCTAssertTrue(formatMenu.waitUntilExists(timeout: 5), "Format menu did not open")
        app.typeKey(.downArrow, modifierFlags: [])
        app.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(
            waitForCondition(timeout: 5) { self.cards.count < initialCount },
            "picking a format should narrow the grid"
        )

        // Re-open Format menu and clear with Any Format
        let activeFormat = element(AccessibilityID.filterChip("Filter by format"))
        XCTAssertTrue(activeFormat.waitUntilExists(timeout: 5))
        activeFormat.click()
        let anyFormat = app.menuItems["Any Format"]
        XCTAssertTrue(anyFormat.waitUntilExists(timeout: 5), "Any Format item missing")
        anyFormat.click()
        XCTAssertEqual(cards.count, initialCount, "clearing format filter should restore all clips")

        // More (whenMore) menu
        let moreChip = element(AccessibilityID.filterChip("More time ranges"))
        XCTAssertTrue(moreChip.waitUntilExists(timeout: 5), "More time ranges chip missing")
        moreChip.click()
        let anyTime = app.menuItems["Any Time"]
        XCTAssertTrue(anyTime.waitUntilExists(timeout: 5), "Any Time item missing")
        anyTime.click()

        // From menu
        let fromChip = element(AccessibilityID.filterChip("Filter by app"))
        XCTAssertTrue(fromChip.waitUntilExists(timeout: 5), "Filter by app chip missing")
        fromChip.click()
        XCTAssertTrue(app.menus.firstMatch.waitUntilExists(timeout: 5), "Filter by app menu did not open")
        app.typeKey(.downArrow, modifierFlags: [])
        app.typeKey(.return, modifierFlags: [])
        XCTAssertTrue(
            waitForCondition(timeout: 5) { self.cards.count < initialCount },
            "picking an app filter should narrow the grid"
        )
        fromChip.click()
        let anyApp = app.menuItems["Any App"]
        XCTAssertTrue(anyApp.waitUntilExists(timeout: 5), "Any App item missing")
        anyApp.click()
        XCTAssertTrue(
            waitForCondition(timeout: 5) { self.cards.count == initialCount },
            "Any App should restore all clips"
        )

        // Toggle a direct chip
        let textChip = element(AccessibilityID.filterChip("Text"))
        XCTAssertTrue(textChip.waitUntilExists(timeout: 5))
        textChip.click()
        XCTAssertTrue(textChip.isSelected, "Text chip should be selected")
        XCTAssertLessThan(cards.count, initialCount, "Text filter should narrow the grid")
        textChip.click()
        XCTAssertFalse(textChip.isSelected, "Re-picking Text chip should clear it")
        XCTAssertEqual(cards.count, initialCount, "clearing Text filter should restore all clips")
    }
}
