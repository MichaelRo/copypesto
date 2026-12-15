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
        let app = launch()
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
}
