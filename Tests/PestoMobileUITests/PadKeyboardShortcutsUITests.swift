// SPDX-License-Identifier: MIT
import UIKit
import XCTest

@MainActor
final class PadKeyboardShortcutsUITests: MobileUITestCase {
    override func setUp() async throws {
        try await super.setUp()
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "iPad hardware keyboard pass")
    }

    func test_onIPad_commandNAndCommandSCreateNoteAndCommandZUndoesDelete() {
        let app = launch(environment: Self.copiesOnTap)
        waitForSeededClips(in: app)

        let search = app.searchFields.firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: timeout))
        search.tap()

        app.typeKey("n", modifierFlags: .command)
        XCTAssertTrue(app.navigationBars["New Note"].waitForExistence(timeout: timeout))
        app.typeText("Shortcut note")
        app.typeKey("s", modifierFlags: .command)
        XCTAssertTrue(app.navigationBars["New Note"].waitForNonExistence(timeout: timeout))

        let created = card(containing: "Shortcut note", in: app)
        XCTAssertTrue(created.waitForExistence(timeout: timeout))
        created.tap()
        _ = waitForSettledFrame(created)

        chooseContextMenuItem("Delete", on: created, in: app)
        XCTAssertTrue(created.waitForNonExistence(timeout: timeout))

        let undo = element(MobileAccessibilityID.undoButton, in: app)
        XCTAssertTrue(undo.waitForExistence(timeout: timeout))
        undo.tap()
        XCTAssertTrue(created.waitForExistence(timeout: timeout))
    }

    func test_onIPadLandscape_tabAndRightArrowsKeepGridAlignedWithoutHorizontalShift() {
        XCUIDevice.shared.orientation = .landscapeLeft
        let app = launch()
        waitForSeededClips(in: app)

        let grid = element(MobileAccessibilityID.clipGrid, in: app)
        XCTAssertTrue(grid.waitForExistence(timeout: timeout))
        let firstCard = app.descendants(matching: .any)
            .matching(identifier: MobileAccessibilityID.clipCard)
            .firstMatch
        XCTAssertTrue(firstCard.waitForExistence(timeout: timeout))
        let initialMinX = firstCard.frame.minX

        app.typeKey(.tab, modifierFlags: [])
        app.typeKey(.rightArrow, modifierFlags: [])
        app.typeKey(.rightArrow, modifierFlags: [])
        app.typeKey(.rightArrow, modifierFlags: [])

        _ = waitForSettledFrame(firstCard)
        let afterMinX = firstCard.frame.minX
        XCTAssertLessThan(
            abs(afterMinX - initialMinX), 24,
            "Tab + right arrows shifted the iPad clip grid horizontally (before=\(initialMinX), after=\(afterMinX))"
        )
    }
}
