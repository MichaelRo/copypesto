// SPDX-License-Identifier: MIT
import XCTest

final class NoResultsAdviceUITests: PestoUITestCase {
    private func searchForNothingWithImageOn() -> XCUIElement {
        launch()
        showOverlay()
        element(AccessibilityID.searchButton).click()
        let field = element(AccessibilityID.searchField)
        XCTAssertTrue(field.waitUntilExists(timeout: 5))
        let imageChip = element(AccessibilityID.filterChip("Image"))
        XCTAssertTrue(imageChip.waitUntilExists(timeout: 5))
        imageChip.click()
        field.click()
        field.typeText("Quarterly")
        return field
    }

    func test_noResultsWithAKindOn_offersClearFilters() {
        _ = searchForNothingWithImageOn()

        let advice = element(AccessibilityID.shelfEmptyStateAdvice)
        XCTAssertTrue(
            advice.waitUntilExists(timeout: 5),
            "no Clear Filters button on an empty search with a filter on"
        )
        advice.click()

        XCTAssertTrue(card(containing: "Quarterly report draft").waitUntilExists(timeout: 5))
    }

    func test_tabThroughTheChips_reachesClearFiltersAndReturnPressesIt() {
        let field = searchForNothingWithImageOn()
        XCTAssertTrue(element(AccessibilityID.shelfEmptyStateAdvice).waitUntilExists(timeout: 5))

        field.typeKey(.tab, modifierFlags: .shift)
        field.typeKey(.return, modifierFlags: [])

        XCTAssertTrue(card(containing: "Quarterly report draft").waitUntilExists(timeout: 5))
    }

    func test_tabToFormatChip_andSpaceOpensItsMenu() {
        launch()
        showOverlay()
        element(AccessibilityID.searchButton).click()
        let field = element(AccessibilityID.searchField)
        XCTAssertTrue(field.waitUntilExists(timeout: 5))

        // Tab past Kind chips to Format.
        let kindCount = ["Text", "Image", "Link", "Code", "Color", "File"]
            .count { element(AccessibilityID.filterChip($0)).exists }
        for _ in 0..<(kindCount + 1) {
            field.typeKey(.tab, modifierFlags: [])
        }
        field.typeKey(.space, modifierFlags: [])

        XCTAssertTrue(app.menuItems["Markdown"].waitUntilExists(timeout: 3))
    }
}
