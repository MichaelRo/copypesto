// SPDX-License-Identifier: MIT
import XCTest

final class CardPinAndExpiryUITests: PestoUITestCase {
    func test_whenCardIsPinnedFromContextMenu_thenPinnedValueAppearsAndUndoReverts() {
        launch()
        showOverlay()

        let target = card(containing: "Quarterly report draft")
        XCTAssertTrue(target.waitUntilExists(timeout: 15))
        XCTAssertFalse(((target.value as? String) ?? "").contains("pinned"))

        target.rightClick()
        let pin = app.menuItems["Pin"].firstMatch
        XCTAssertTrue(pin.waitUntilExists(timeout: 5))
        pin.click()

        XCTAssertTrue(
            waitForCondition(timeout: 5) { ((target.value as? String) ?? "").contains("pinned") },
            "card reports pinned in accessibility value"
        )

        overlay.typeKey("z", modifierFlags: .command)
        XCTAssertTrue(
            waitForCondition(timeout: 5) { !((target.value as? String) ?? "").contains("pinned") },
            "⌘Z unpins the card"
        )
    }

    func test_whenBurnAfterPasteIsSet_thenCardBurnsAndUndoRestores() {
        launch()
        showOverlay()

        let target = card(containing: "Team lunch")
        XCTAssertTrue(target.waitUntilExists(timeout: 15))
        target.rightClick()

        let expiry = app.menuItems["Set Expiry"].firstMatch
        XCTAssertTrue(expiry.waitUntilExists(timeout: 5))
        expiry.hover()

        let burn = app.menuItems["Burn After Paste"].firstMatch
        XCTAssertTrue(burn.waitUntilExists(timeout: 5))
        burn.click()

        XCTAssertTrue(
            waitForCondition(timeout: 5) { ((target.value as? String) ?? "").contains("burns after paste") },
            "card shows burn-after-paste badge"
        )

        overlay.typeKey("z", modifierFlags: .command)
        XCTAssertTrue(
            waitForCondition(timeout: 5) { !((target.value as? String) ?? "").contains("burns after paste") },
            "⌘Z clears Burn After Paste"
        )
    }
}
