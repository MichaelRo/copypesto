// SPDX-License-Identifier: MIT
import UIKit
import XCTest

/// A collection opens at its first clip, wherever the scope before it was scrolled to (December 3, note 10).
@MainActor
final class CollectionScrollUITests: MobileUITestCase {
    func test_whenScrollingToTheEndAtAccessibilityXL_thenTheLastCollectionIsFullyVisible() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "the compact library pass")
        let app = launch(
            environment: ["PESTO_UITEST_LONG_COLLECTION": "1"],
            arguments: ["-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityXL"]
        )
        let row = element(MobileAccessibilityID.chipRow, in: app)
        let name = "Quarterly planning and travel arrangements for the whole team"
        let chip = row.buttons[name]
        let add = element(MobileAccessibilityID.newCollectionChip, in: app)
        XCTAssertTrue(chip.waitForExistence(timeout: timeout))
        for _ in 0..<3 {
            row.swipeLeft()
        }
        XCTAssertTrue(add.isHittable)
        XCTAssertTrue(row.frame.contains(chip.frame), "the trailing chip should settle fully inside the strip")
        chooseContextMenuItem("Show Full Name", on: chip, in: app)
        let preview = app.staticTexts[MobileAccessibilityID.collectionNamePreview]
        XCTAssertTrue(preview.waitForExistence(timeout: timeout))
        XCTAssertEqual(preview.label, name)
        XCTAssertTrue(app.windows.firstMatch.frame.contains(preview.frame))
    }

    func test_whenTheCollectionNameExceedsTheChip_thenHoldingItShowsTheFullName() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "the compact chip-strip pass")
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

        let trip: XCUIElement
        if UIDevice.current.userInterfaceIdiom == .phone {
            let chipRow = element(MobileAccessibilityID.chipRow, in: app)
            trip = chipRow.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Trip")).firstMatch
        } else {
            let sidebar = element(MobileAccessibilityID.sidebar, in: app)
            if !sidebar.exists { app.buttons["Show Sidebar"].firstMatch.tap() }
            XCTAssertTrue(sidebar.waitForExistence(timeout: timeout))
            trip = sidebar.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Trip")).firstMatch
        }
        XCTAssertTrue(trip.waitForExistence(timeout: timeout))
        trip.tap()
        XCTAssertTrue(card(containing: "Filler clip 23", in: app).waitForExistence(timeout: timeout))
        capture("collection-opened")
        XCTAssertTrue(visibleCard(containing: "Filler clip 23", in: app), "the collection's newest clip is on screen")
        XCTAssertFalse(visibleCard(containing: "copypesto.net", in: app), "not the link at the collection's end")
    }
}
