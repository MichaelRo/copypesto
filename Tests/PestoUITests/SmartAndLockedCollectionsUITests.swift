// SPDX-License-Identifier: MIT
import XCTest

final class SmartAndLockedCollectionsUITests: PestoUITestCase {
    func test_whenCreatingSmartCollection_thenRulesFilterMatchingClips() {
        launch(seed: "basic")
        send(.openSettings)
        XCTAssertTrue(settingsWindow.waitUntilExists(timeout: 10))
        element(AccessibilityID.settingsSidebar("Collections")).click()

        let addCollection = settingsWindow.buttons["Add Collection"].firstMatch
        XCTAssertTrue(addCollection.waitUntilExists(timeout: 5))
        addCollection.click()

        let nameField = settingsWindow.sheets.firstMatch.textFields.firstMatch
        XCTAssertTrue(nameField.waitUntilExists(timeout: 5))
        nameField.click()
        nameField.typeText("TextOnly")

        let smartSegment = settingsWindow.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@", "Smart"))
            .firstMatch
        XCTAssertTrue(smartSegment.waitUntilExists(timeout: 5))
        smartSegment.click()

        let saveButton = settingsWindow.buttons["Save"].firstMatch
        XCTAssertTrue(saveButton.waitUntilExists(timeout: 5))
        saveButton.click()

        settingsWindow.typeKey("w", modifierFlags: .command)
        showOverlay()
        let allCount = cards.count
        let chip = element(AccessibilityID.collectionChip("TextOnly"))
        XCTAssertTrue(chip.waitUntilExists(timeout: 5))
        chip.click()
        XCTAssertTrue(chip.isSelected, "TextOnly chip should be selected")
        XCTAssertTrue(
            waitForCondition(timeout: 5) { self.cards.firstMatch.exists && self.cards.count < allCount },
            "smart collection should filter to matching text clips (\(cards.count) vs \(allCount))"
        )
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
        XCTAssertTrue(
            waitForCondition(timeout: 3) { lockedText.exists },
            "refused authentication keeps collection locked"
        )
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
        let initialCount = cards.count
        XCTAssertGreaterThan(initialCount, 0)

        let searchButton = element(AccessibilityID.searchButton)
        XCTAssertTrue(searchButton.waitUntilExists(timeout: 5))
        searchButton.click()
        let moreRanges = element(AccessibilityID.filterChip("More time ranges"))
        XCTAssertTrue(moreRanges.waitUntilExists(timeout: 5))
        moreRanges.click()

        let customRangeItem = app.menuItems["Custom Date Range\u{2026}"].firstMatch
        XCTAssertTrue(customRangeItem.waitUntilExists(timeout: 5))
        customRangeItem.click()

        let customRow = element(AccessibilityID.customDateRangeRow)
        XCTAssertTrue(customRow.waitUntilExists(timeout: 5), "custom date range popover did not open")
        let apply = element(AccessibilityID.customDateApplyButton)
        XCTAssertTrue(apply.waitUntilExists(timeout: 5))
        apply.click()
        waitForNonExistence(customRow, timeout: 5, "Apply should dismiss custom date range popover")

        moreRanges.click()
        let customRangeAgain = app.menuItems["Custom Date Range\u{2026}"].firstMatch
        XCTAssertTrue(customRangeAgain.waitUntilExists(timeout: 5))
        customRangeAgain.click()
        let clear = element(AccessibilityID.customDateClearButton)
        XCTAssertTrue(clear.waitUntilExists(timeout: 5), "Clear button missing in custom date range")
        clear.click()
        XCTAssertTrue(cards.firstMatch.waitUntilExists(timeout: 5))
        XCTAssertEqual(cards.count, initialCount, "clearing custom date range should restore all clips")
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
        let wasPinned = pin.isSelected
        pin.click()
        XCTAssertTrue(
            waitForCondition(timeout: 3) { pin.isSelected != wasPinned },
            "pin chip should toggle selected state"
        )

        let color = clipWindow.descendants(matching: .any).matching(identifier: AccessibilityID.clipInspectorColor)
            .firstMatch
        XCTAssertTrue(color.waitUntilExists(timeout: 5))
        color.click()
        let teal = app.menuItems["Teal"].firstMatch
        XCTAssertTrue(teal.waitUntilExists(timeout: 5), "color menu did not open")
        teal.click()
        XCTAssertTrue(
            waitForCondition(timeout: 3) { color.label.localizedCaseInsensitiveContains("Teal") },
            "color chip should reflect Teal, got: \(color.label)"
        )

        let more = clipWindow.descendants(matching: .any).matching(identifier: AccessibilityID.clipInspectorMore)
            .firstMatch
        XCTAssertTrue(more.waitUntilExists(timeout: 5))
        more.click()
        let setExpiry = app.menuItems["Set Expiry"].firstMatch
        XCTAssertTrue(setExpiry.waitUntilExists(timeout: 5), "Set Expiry submenu missing in More menu")
        setExpiry.hover()
        let oneHour = app.menuItems["Expire in 1 Hour"].firstMatch
        XCTAssertTrue(oneHour.waitUntilExists(timeout: 5), "Expire in 1 Hour item missing")
        oneHour.click()
        let expiry = clipWindow.descendants(matching: .any).matching(identifier: AccessibilityID.clipInspectorExpiry)
            .firstMatch
        XCTAssertTrue(expiry.waitUntilExists(timeout: 5), "expiry chip should appear after setting 1 Hour expiry")

        clipWindow.typeKey(.escape, modifierFlags: [])
        waitForNonExistence(clipWindow, timeout: 5, "Esc closes the Clip window")
    }
}
