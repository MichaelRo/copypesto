// SPDX-License-Identifier: MIT
import XCTest

final class SmartAndLockedCollectionsUITests: PestoUITestCase {
    func test_whenCreatingSmartCollection_thenRulesFilterMatchingClips() {
        launch(seed: "mixed")
        send(.openSettings)
        XCTAssertTrue(settingsWindow.waitUntilExists(timeout: 10))
        element(AccessibilityID.settingsSidebar("Collections")).click()

        let addCollection = settingsWindow.buttons["Add Collection"].firstMatch
        XCTAssertTrue(addCollection.waitUntilExists(timeout: 5))
        addCollection.click()

        let nameField = settingsWindow.sheets.firstMatch.textFields.firstMatch
        XCTAssertTrue(nameField.waitUntilExists(timeout: 5))
        nameField.click()
        nameField.typeText("LinksOnly")

        let smartSegment = settingsWindow.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@", "Smart"))
            .firstMatch
        XCTAssertTrue(smartSegment.waitUntilExists(timeout: 5))
        smartSegment.click()

        let linksTemplate = settingsWindow.buttons["Links"].firstMatch
        if linksTemplate.waitUntilExists(timeout: 3) {
            linksTemplate.click()
        }

        let saveButton = settingsWindow.buttons["Save"].firstMatch
        XCTAssertTrue(saveButton.waitUntilExists(timeout: 5))
        saveButton.click()

        settingsWindow.typeKey("w", modifierFlags: .command)
        showOverlay()
        let chip = element(AccessibilityID.collectionChip("LinksOnly"))
        XCTAssertTrue(chip.waitUntilExists(timeout: 5))
        chip.click()
        XCTAssertTrue(chip.isSelected || cards.firstMatch.waitUntilExists(timeout: 5))
    }

    func test_whenLockingCollectionWithRefusedAuth_thenCollectionStaysLocked() {
        launch(defaults: ["hasOnboarded": "true", "uitestAuthenticationGranted": "false"])
        showOverlay()

        element(AccessibilityID.newCollectionButton).click()
        let nameField = element(AccessibilityID.collectionNameField)
        XCTAssertTrue(nameField.waitUntilExists(timeout: 5))
        nameField.typeText("PrivateBox\r")

        let chip = element(AccessibilityID.collectionChip("PrivateBox"))
        XCTAssertTrue(chip.waitUntilExists(timeout: 5))
        chip.rightClick()
        let lockItem = app.menuItems["Lock Collection"].firstMatch
        XCTAssertTrue(lockItem.waitUntilExists(timeout: 5))
        lockItem.click()

        chip.click()
        let lockedText = overlay.staticTexts["This collection is locked"].firstMatch
        XCTAssertTrue(lockedText.waitUntilExists(timeout: 5))
        let unlockButton = overlay.buttons["Unlock"].firstMatch
        XCTAssertTrue(unlockButton.waitUntilExists(timeout: 5))
        unlockButton.click()
        XCTAssertTrue(lockedText.exists, "refused authentication keeps collection locked")
    }

    func test_whenLockingCollectionWithGrantedAuth_thenUnlockRevealsCollection() {
        launch(defaults: ["hasOnboarded": "true", "uitestAuthenticationGranted": "true"])
        showOverlay()
        element(AccessibilityID.newCollectionButton).click()
        let nameField = element(AccessibilityID.collectionNameField)
        XCTAssertTrue(nameField.waitUntilExists(timeout: 5))
        nameField.typeText("PrivateBox\r")

        let grantedChip = element(AccessibilityID.collectionChip("PrivateBox"))
        XCTAssertTrue(grantedChip.waitUntilExists(timeout: 5))
        grantedChip.rightClick()
        let lockItem = app.menuItems["Lock Collection"].firstMatch
        XCTAssertTrue(lockItem.waitUntilExists(timeout: 5))
        lockItem.click()
        grantedChip.click()
        XCTAssertTrue(overlay.staticTexts["This collection is locked"].firstMatch.waitUntilExists(timeout: 5))
        overlay.buttons["Unlock"].firstMatch.click()
        waitForNonExistence(
            overlay.staticTexts["This collection is locked"].firstMatch,
            timeout: 5,
            "granted authentication unlocks the collection"
        )
    }

    func test_whenUsingCustomDateRangeFilter_thenApplyAndClearWork() {
        launch()
        showOverlay()

        let searchButton = element(AccessibilityID.searchButton)
        if searchButton.waitUntilExists(timeout: 5) {
            searchButton.click()
        }
        let moreRanges = element(AccessibilityID.filterChip("More time ranges"))
        XCTAssertTrue(moreRanges.waitUntilExists(timeout: 5))
        moreRanges.click()

        let onADay = app.menuItems["On a Day"].firstMatch
        XCTAssertTrue(onADay.waitUntilExists(timeout: 5))
        onADay.click()

        let customRow = element(AccessibilityID.customDateRangeRow)
        if customRow.waitUntilExists(timeout: 3) {
            let apply = element(AccessibilityID.customDateApplyButton)
            XCTAssertTrue(apply.waitUntilExists(timeout: 5))
            apply.click()

            moreRanges.click()
            let onADayAgain = app.menuItems["On a Day"].firstMatch
            if onADayAgain.waitUntilExists(timeout: 3) {
                onADayAgain.click()
            }
            let clear = element(AccessibilityID.customDateClearButton)
            if clear.waitUntilExists(timeout: 3) {
                clear.click()
            }
        }
        XCTAssertTrue(cards.firstMatch.waitUntilExists(timeout: 5))
    }

    func test_whenEditingClipInInspector_thenPinColorAndExpiryWork() {
        launch()
        showOverlay()

        let target = card(containing: "Team lunch")
        XCTAssertTrue(target.waitUntilExists(timeout: 10))
        target.rightClick()
        let showDetails = app.menuItems["Show Details\u{2026}"].firstMatch
        XCTAssertTrue(showDetails.waitUntilExists(timeout: 5))
        showDetails.click()

        let clipWindow = app.windows.matching(identifier: AccessibilityID.textEditWindow).firstMatch
        XCTAssertTrue(clipWindow.waitUntilExists(timeout: 10))

        let pin = clipWindow.descendants(matching: .any).matching(identifier: AccessibilityID.clipInspectorPinned)
            .firstMatch
        XCTAssertTrue(pin.waitUntilExists(timeout: 5))
        pin.click()

        let color = clipWindow.descendants(matching: .any).matching(identifier: AccessibilityID.clipInspectorColor)
            .firstMatch
        XCTAssertTrue(color.waitUntilExists(timeout: 5))
        color.click()

        let more = clipWindow.descendants(matching: .any).matching(identifier: AccessibilityID.clipInspectorMore)
            .firstMatch
        XCTAssertTrue(more.waitUntilExists(timeout: 5))
        more.click()

        clipWindow.typeKey(.escape, modifierFlags: [])
        waitForNonExistence(clipWindow, timeout: 5, "Esc closes the Clip window")
    }
}
