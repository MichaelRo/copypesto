// SPDX-License-Identifier: MIT
import UIKit
import XCTest

@MainActor
final class BulkSelectionActionsUITests: MobileUITestCase {
    func test_whenTwoClipsAreSelected_thenDeleteAndUndoRestoreBoth() {
        let app = launch()
        waitForSeededClips(in: app, atLeast: 2)
        let first = card(containing: "Packing list", in: app)
        let second = card(containing: "3F7D4E", in: app)
        XCTAssertTrue(first.waitForExistence(timeout: timeout))
        XCTAssertTrue(second.waitForExistence(timeout: timeout))

        let select = element(MobileAccessibilityID.selectClipsButton, in: app)
        XCTAssertTrue(select.waitForExistence(timeout: timeout))
        select.tap()

        first.tap()
        second.tap()

        let deleteBtn = app.buttons["Delete"].firstMatch
        XCTAssertTrue(deleteBtn.waitForExistence(timeout: timeout))
        deleteBtn.tap()

        let sheetDelete = app.sheets.buttons["Delete"].firstMatch
        if sheetDelete.waitForExistence(timeout: 3) {
            sheetDelete.tap()
        } else {
            let buttons = app.buttons.matching(NSPredicate(format: "label == 'Delete'"))
            if buttons.count > 1 {
                buttons.element(boundBy: buttons.count - 1).tap()
            }
        }

        XCTAssertTrue(first.waitForNonExistence(timeout: timeout), "first selected clip is deleted")
        XCTAssertTrue(second.waitForNonExistence(timeout: timeout), "second selected clip is deleted")

        let undo = element(MobileAccessibilityID.undoButton, in: app)
        XCTAssertTrue(undo.waitForExistence(timeout: timeout))
        undo.tap()

        XCTAssertTrue(first.waitForExistence(timeout: timeout), "Undo restores first clip")
        XCTAssertTrue(second.waitForExistence(timeout: timeout), "Undo restores second clip")
    }
}
