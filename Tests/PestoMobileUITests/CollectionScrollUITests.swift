// SPDX-License-Identifier: MIT
import XCTest

/// A collection opens at its first clip, wherever the scope before it was scrolled to (December 3, note 10).
@MainActor
final class CollectionScrollUITests: MobileUITestCase {
    func test_whenTheCollectionNameExceedsTheChip_thenHoldingItShowsTheFullName() {
        let app = launch(environment: ["PESTO_UITEST_LONG_COLLECTION": "1"])
        waitForSeededClips(in: app)
        let fullName = "Quarterly planning and travel arrangements for the whole team"
        let chip = element(MobileAccessibilityID.chipRow, in: app).buttons[fullName]
        XCTAssertTrue(chip.waitForExistence(timeout: timeout))
        chip.press(forDuration: 0.8)
        let preview = app.staticTexts[MobileAccessibilityID.collectionNamePreview]
        XCTAssertTrue(preview.waitForExistence(timeout: timeout))
        XCTAssertEqual(preview.label, fullName)
    }

    func test_whenAllIsScrolledToItsEndAndACollectionOpens_thenTheCollectionStartsAtItsTop() {
        let app = launch(environment: ["PESTO_UITEST_EXTRA_CLIPS": "24", "PESTO_UITEST_FILL_COLLECTION": "1"])
        waitForSeededClips(in: app)
        for _ in 0..<8 {
            app.swipeUp()
        }
        XCTAssertTrue(
            visibleCard(containing: "copypesto.net", in: app),
            "All is scrolled to the filed link near its end"
        )

        let chipRow = element(MobileAccessibilityID.chipRow, in: app)
        let trip = chipRow.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Trip")).firstMatch
        XCTAssertTrue(trip.waitForExistence(timeout: timeout))
        trip.tap()
        XCTAssertTrue(card(containing: "Filler clip 23", in: app).waitForExistence(timeout: timeout))
        capture("collection-opened")
        XCTAssertTrue(visibleCard(containing: "Filler clip 23", in: app), "the collection's newest clip is on screen")
        XCTAssertFalse(visibleCard(containing: "copypesto.net", in: app), "not the link at the collection's end")
    }
}
