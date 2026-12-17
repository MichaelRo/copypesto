// SPDX-License-Identifier: MIT
import XCTest

final class TopShelfUndoUITests: PestoUITestCase {
    func test_whenDeletingClipAndCollectionOnTopShelf_thenCommandZShowsUndoAndRestoresInPlace() {
        launch(defaults: ["hasOnboarded": "true", "shelfPosition": "underNotch"])
        showOverlay()
        XCTAssertLessThan(overlay.frame.minY, 100, "underNotch shelf must sit at the top of the screen")

        // Delete first clip and restore with ⌘Z
        let firstLabel = cards.firstMatch.label
        overlay.typeKey(.delete, modifierFlags: [])
        let confirm = element(AccessibilityID.deleteConfirmButton)
        XCTAssertTrue(confirm.waitUntilExists(timeout: 5))
        confirm.click()

        let deletedCard = cards.matching(NSPredicate(format: "label == %@", firstLabel)).firstMatch
        waitForNonExistence(deletedCard, timeout: 5, "clip should be removed after confirm")
        assertUndoBannerIsVisible()

        overlay.typeKey("z", modifierFlags: .command)
        XCTAssertTrue(deletedCard.waitUntilExists(timeout: 5), "⌘Z should restore deleted clip")
        XCTAssertEqual(cards.firstMatch.label, firstLabel, "restored clip should return in place")

        // Create and delete a collection, then restore with ⌘Z
        element(AccessibilityID.newCollectionButton).click()
        let nameField = element(AccessibilityID.collectionNameField)
        XCTAssertTrue(nameField.waitUntilExists(timeout: 5))
        nameField.click()
        nameField.typeText("TopWork\r")
        let chip = element(AccessibilityID.collectionChip("TopWork"))
        XCTAssertTrue(chip.waitUntilExists(timeout: 5))

        chip.rightClick()
        overlay.menuItems["Delete"].click()
        waitForNonExistence(chip, timeout: 5, "collection should be deleted")
        assertUndoBannerIsVisible()

        overlay.typeKey("z", modifierFlags: .command)
        XCTAssertTrue(chip.waitUntilExists(timeout: 5), "⌘Z should restore deleted collection")
    }

    private func assertUndoBannerIsVisible(file: StaticString = #filePath, line: UInt = #line) {
        let banner = element(AccessibilityID.undoBanner)
        XCTAssertTrue(banner.waitUntilExists(timeout: 5), "undo banner missing", file: file, line: line)
        XCTAssertTrue(banner.isHittable, "undo banner must be reachable", file: file, line: line)
        XCTAssertTrue(
            overlay.frame.contains(banner.frame), "undo banner must fit inside the top shelf", file: file, line: line
        )
    }
}
