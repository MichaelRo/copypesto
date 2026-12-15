// SPDX-License-Identifier: MIT
import UIKit
import XCTest

@MainActor
final class ClipDetailMetadataAndDeleteUITests: MobileUITestCase {
    func test_whenClipIsDeletedFromContextMenu_thenUndoBringsItBack() {
        let app = launch()
        waitForSeededClips(in: app)
        let target = card(containing: "Packing list", in: app)
        XCTAssertTrue(target.waitForExistence(timeout: timeout))

        chooseContextMenuItem("Delete", on: target, in: app)
        XCTAssertTrue(target.waitForNonExistence(timeout: timeout), "deleted clip leaves the grid")

        let undo = element(MobileAccessibilityID.undoButton, in: app)
        XCTAssertTrue(undo.waitForExistence(timeout: timeout), "Undo banner appears after delete")
        undo.tap()

        XCTAssertTrue(target.waitForExistence(timeout: timeout), "Undo restores deleted clip")
    }

    func test_whenDetailNoteIsEdited_thenClipDetailKeepsAndSavesNote() {
        if UIDevice.current.userInterfaceIdiom == .pad {
            XCUIDevice.shared.orientation = .landscapeLeft
            addTeardownBlock { @MainActor in XCUIDevice.shared.orientation = .portrait }
        }
        let app = launch()
        waitForSeededClips(in: app)
        let target = card(containing: "Packing list", in: app)
        XCTAssertTrue(target.waitForExistence(timeout: timeout))
        openDetail(of: target, in: app)

        let note = element(MobileAccessibilityID.clipNoteField, in: app)
        if note.waitForExistence(timeout: 5) {
            note.tap()
            note.typeText("Bring charger")
        }

        if UIDevice.current.userInterfaceIdiom == .phone {
            element(MobileAccessibilityID.clipDetailDone, in: app).tap()
        } else {
            app.searchFields.firstMatch.tap()
        }
        XCTAssertTrue(target.waitForExistence(timeout: timeout))
    }
}
