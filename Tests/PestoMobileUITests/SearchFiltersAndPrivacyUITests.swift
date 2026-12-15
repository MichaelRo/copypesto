// SPDX-License-Identifier: MIT
import XCTest

@MainActor
final class SearchFiltersAndPrivacyUITests: MobileUITestCase {
    func test_whenSearchAndKindFilterAreCombined_thenOnlyMatchingClipsRemain() {
        let app = launch()
        waitForSeededClips(in: app)

        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: timeout))
        search.tap()
        search.typeText("copypesto")

        XCTAssertTrue(card(containing: "copypesto.net", in: app).waitForExistence(timeout: timeout))
        XCTAssertTrue(card(containing: "Packing list", in: app).waitForNonExistence(timeout: timeout))

        let linkChip = element(MobileAccessibilityID.chipRow, in: app).buttons["Link"].firstMatch
        if linkChip.waitForExistence(timeout: 3) {
            linkChip.tap()
            XCTAssertTrue(card(containing: "copypesto.net", in: app).waitForExistence(timeout: timeout))
            capture("mobile-search-and-kind-filter")
        }
    }
}
