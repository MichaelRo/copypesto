// SPDX-License-Identifier: MIT
import XCTest

final class CollectionEditPopoverUITests: PestoUITestCase {
    private func createCollection(named name: String) -> XCUIElement {
        element(AccessibilityID.newCollectionButton).click()
        let nameField = element(AccessibilityID.collectionNameField)
        XCTAssertTrue(nameField.waitUntilExists(timeout: 5))
        nameField.click()
        nameField.typeText("\(name)\r")
        let chip = element(AccessibilityID.collectionChip(name))
        XCTAssertTrue(chip.waitUntilExists(timeout: 5))
        return chip
    }

    func test_whenCollectionIsRenamedAndDeletedFromPopover_thenChipUpdatesAndUndoRestores() {
        launch()
        showOverlay()
        let chip = createCollection(named: "Work")
        XCTAssertTrue(chip.waitUntilExists(timeout: 15))
        chip.rightClick()

        let editItem = app.menuItems["Edit\u{2026}"].firstMatch
        XCTAssertTrue(editItem.waitUntilExists(timeout: 5))
        editItem.click()

        let field = overlay.textFields.firstMatch
        XCTAssertTrue(field.waitUntilExists(timeout: 5), "Edit Collection popover opens with name field")
        capture("collection-edit-popover")
        field.click()
        field.typeKey("a", modifierFlags: .command)
        field.typeText("Client Work\r")

        let renamed = element(AccessibilityID.collectionChip("Client Work"))
        XCTAssertTrue(renamed.waitUntilExists(timeout: 5), "collection chip updates to new name")

        renamed.rightClick()
        XCTAssertTrue(editItem.waitUntilExists(timeout: 5))
        editItem.click()

        let deleteBtn = overlay.buttons["Delete Collection"].firstMatch
        XCTAssertTrue(deleteBtn.waitUntilExists(timeout: 5))
        deleteBtn.click()
        let confirm = overlay.buttons["Delete"].firstMatch
        if confirm.waitUntilExists(timeout: 2) { confirm.click() }

        waitForNonExistence(renamed, timeout: 5, "deleted collection chip disappears")
        overlay.typeKey("z", modifierFlags: .command)
        XCTAssertTrue(renamed.waitUntilExists(timeout: 5), "⌘Z restores deleted collection")
    }
}
