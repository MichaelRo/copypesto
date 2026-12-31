// SPDX-License-Identifier: MIT
import UIKit
import XCTest

/// The long-press menu's order (Delete in the top row, never at the bottom), New Collection… in Add to Collection and
/// the Mark action on a selection.
@MainActor
final class CardMenuOrderUITests: MobileUITestCase {
    override func setUp() async throws {
        try await super.setUp()
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "the iPhone pass")
    }

    func test_whenLongPressingACard_thenDeleteIsInTheTopRowAndNotAtTheBottom() {
        let app = launch()
        let target = card(containing: "Packing list", in: app)
        XCTAssertTrue(target.waitForExistence(timeout: timeout))
        pressForContextMenu(target, in: app)
        let delete = app.buttons["Delete"].firstMatch
        let organize = app.buttons["Add to Collection"].firstMatch
        XCTAssertTrue(delete.waitForExistence(timeout: timeout), "Delete is in the menu")
        XCTAssertTrue(organize.waitForExistence(timeout: timeout))
        XCTAssertEqual(app.buttons.matching(identifier: "Delete").count, 1, "Delete appears once")
        XCTAssertLessThan(delete.frame.minY, organize.frame.minY, "Delete is in the top row, above the rows")
        capture("iphone-card-menu-top-row")
    }

    func test_whenPinIsChosenFromTheTopRow_thenTheMenuCloses() {
        let app = launch()
        let target = card(containing: "Packing list", in: app)
        XCTAssertTrue(target.waitForExistence(timeout: timeout))
        chooseContextMenuItem("Pin", on: target, in: app)
        XCTAssertTrue(
            app.buttons["Add to Collection"].firstMatch.waitForNonExistence(timeout: timeout),
            "a palette row kept the menu open after Pin, and the next tap only closed it"
        )
        XCTAssertTrue(card(containing: "Packing list", in: app).waitForExistence(timeout: timeout))
    }

    func test_whenChoosingNewCollectionInAddToCollection_thenTheCollectionIsCreatedWithTheClip() {
        let app = launch()
        let target = card(containing: "Packing list", in: app)
        XCTAssertTrue(target.waitForExistence(timeout: timeout))
        chooseContextMenuItem("Add to Collection", on: target, in: app)
        let create = app.buttons["New Collection\u{2026}"].firstMatch
        XCTAssertTrue(create.waitForExistence(timeout: timeout), "New Collection\u{2026} closes the submenu")
        withoutIdleAnimationWait(in: app) { create.tap() }
        let name = element(MobileAccessibilityID.collectionNameField, in: app)
        XCTAssertTrue(name.waitForExistence(timeout: timeout))
        name.tap()
        name.typeText("Errands")
        app.buttons["Add"].firstMatch.tap()
        XCTAssertTrue(
            app.buttons["Errands"].firstMatch.waitForExistence(timeout: timeout),
            "the collection chip exists"
        )
        let chip = app.buttons["Errands"].firstMatch
        for _ in 0..<2 where app.buttons["All"].firstMatch.isSelected {
            chip.coordinate(withNormalizedOffset: CGVector(dx: 0.3, dy: 0.5)).tap()
            RunLoop.current.run(until: Date.now.addingTimeInterval(1))
        }
        XCTAssertTrue(
            app.buttons["All"].firstMatch.waitForNonSelected(timeout: timeout), "the Errands chip filters the library"
        )
        XCTAssertTrue(card(containing: "Packing list", in: app).waitForExistence(timeout: timeout))
        XCTAssertFalse(visibleCard(containing: "#3F7D4E", in: app), "only that clip moved")
    }

    func test_whenSeveralClipsAreSelected_thenMarkAppliesToAllOfThem() {
        let app = launch()
        waitForSeededClips(in: app)
        element(MobileAccessibilityID.selectClipsButton, in: app).tap()
        XCTAssertTrue(app.staticTexts["0 clips selected"].waitForExistence(timeout: timeout))
        cards(in: app).element(boundBy: 0).tap()
        cards(in: app).element(boundBy: 1).tap()
        XCTAssertTrue(app.staticTexts["2 clips selected"].waitForExistence(timeout: timeout))
        let mark = element(MobileAccessibilityID.markSelectedMenu, in: app)
        XCTAssertTrue(mark.waitForExistence(timeout: timeout), "the selection bar offers Mark")
        withoutIdleAnimationWait(in: app) {
            mark.tap()
            let red = app.buttons["Red"].firstMatch
            XCTAssertTrue(red.waitForExistence(timeout: timeout))
            red.tap()
        }
        waitForNonExistence(app.staticTexts["2 clips selected"], timeout: 5, "the selection ends")
        let marked = cards(in: app).matching(NSPredicate(format: "label CONTAINS[c] 'red'"))
        XCTAssertGreaterThanOrEqual(marked.count, 2, "both clips carry the mark")
    }

    func test_whenSeveralTextsAreSelected_thenPrivacyTreatsThemAllAsSecret() {
        let app = launch()
        waitForSeededClips(in: app)
        element(MobileAccessibilityID.selectClipsButton, in: app).tap()
        XCTAssertTrue(app.staticTexts["0 clips selected"].waitForExistence(timeout: timeout))
        card(containing: "Packing list", in: app).tap()
        card(containing: "Gate B7", in: app).tap()
        XCTAssertTrue(app.staticTexts["2 clips selected"].waitForExistence(timeout: timeout))
        let privacy = element(MobileAccessibilityID.privacySelectedMenu, in: app)
        XCTAssertTrue(
            privacy.waitForExistence(timeout: timeout),
            "the selection bar offers Privacy (December 3, note 3)"
        )
        privacy.tap()
        XCTAssertTrue(app.buttons["Mark as Sensitive"].firstMatch.waitForExistence(timeout: timeout))
        let secret = app.buttons["Treat as Secret"].firstMatch
        XCTAssertTrue(secret.waitForExistence(timeout: timeout))
        secret.tap()
        waitForNonExistence(app.staticTexts["2 clips selected"], timeout: 5, "the selection ends")
        XCTAssertTrue(card(containing: "Packing list", in: app).waitForNonExistence(timeout: timeout), "hidden")
        XCTAssertFalse(card(containing: "Gate B7", in: app).exists, "both hidden")
    }

    func test_whenOpeningTheMarkMenu_thenItListsTenColors() {
        let app = launch()
        waitForSeededClips(in: app)
        element(MobileAccessibilityID.selectClipsButton, in: app).tap()
        XCTAssertTrue(app.staticTexts["0 clips selected"].waitForExistence(timeout: timeout))
        cards(in: app).element(boundBy: 0).tap()
        let mark = element(MobileAccessibilityID.markSelectedMenu, in: app)
        XCTAssertTrue(mark.waitForExistence(timeout: timeout), "the selection bar offers Mark")
        let colors = ["Red", "Orange", "Yellow", "Green", "Blue", "Purple", "Pink", "Teal", "Brown", "Graphite"]
        withoutIdleAnimationWait(in: app) {
            mark.tap()
            for color in colors {
                XCTAssertTrue(
                    app.buttons[color].firstMatch.waitForExistence(timeout: timeout), "the Mark menu lists \(color)"
                )
            }
            app.buttons["Teal"].firstMatch.tap()
        }
        let marked = cards(in: app).matching(NSPredicate(format: "label CONTAINS[c] 'teal'"))
        XCTAssertGreaterThanOrEqual(marked.count, 1, "the clip carries the Teal mark")
    }

    func test_whenLongPressingACard_thenTheMenuAndThePreviewOpenItsDetails() {
        let app = launch()
        waitForSeededClips(in: app)
        let target = card(containing: "Pesto night at Dana", in: app)
        XCTAssertTrue(target.waitForExistence(timeout: timeout))
        let grid = element(MobileAccessibilityID.clipGrid, in: app)
        let safeBottomY = app.windows.firstMatch.frame.maxY - 140
        for _ in 0..<3 where !target.isHittable || target.frame.midY > safeBottomY {
            grid.swipeUp()
            _ = waitForSettledFrame(target)
        }
        pressForContextMenu(target, in: app)

        XCTAssertTrue(
            app.buttons["Edit"].firstMatch.waitForExistence(timeout: timeout),
            "menu offers Edit for a text-editable clip"
        )
        XCTAssertFalse(app.buttons["Edit Details"].firstMatch.exists, "legacy Edit Details label must be gone")

        let preview = app.buttons["Preview"].firstMatch
        XCTAssertTrue(preview.waitForExistence(timeout: timeout))
        preview.tap()

        let editInPreview = app.buttons["Edit"].firstMatch
        XCTAssertTrue(
            editInPreview.waitForExistence(timeout: timeout),
            "ClipPreviewView offers Edit for a text-editable clip"
        )
        editInPreview.tap()
        XCTAssertTrue(
            element(MobileAccessibilityID.clipTitleField, in: app).waitForExistence(timeout: timeout),
            "tapping Edit in the preview opens ClipDetailView"
        )
    }
}

private extension XCUIElement {
    func waitForNonSelected(timeout: TimeInterval) -> Bool {
        let deadline = Date.now.addingTimeInterval(timeout)
        while isSelected, Date.now < deadline {
            RunLoop.current.run(until: Date.now.addingTimeInterval(0.2))
        }
        return !isSelected
    }
}
