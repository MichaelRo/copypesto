// SPDX-License-Identifier: MIT
import XCTest

/// Audit P-04: "Clear History → Last 5 minutes" used to delete everything OLDER than five minutes, with no
/// confirmation, from the menu, `pesto://clear` and AppleScript alike.
final class ClearHistoryTests: PestoUITestCase {
    private func chooseClear(_ identifier: String) throws {
        // Closing the shelf restores focus to the previous app; activate Pesto before clicking its status item so
        // XCTest does not drop the submenu click on a deactivated app.
        app.activate()
        let statusItem = try statusItemOrSkip()
        statusItem.click()
        let parent = app.menuItems["Clear History"]
        XCTAssertTrue(parent.waitUntilExists(timeout: 5), "status menu has no Clear History")
        parent.hover()
        let item = app.menuItems.matching(identifier: identifier).firstMatch
        XCTAssertTrue(item.waitUntilExists(timeout: 5), "submenu item \(identifier) missing")
        let deadline = Date().addingTimeInterval(5)
        while !item.isHittable, Date() < deadline {
            parent.hover()
            RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        }
        XCTAssertTrue(item.isHittable, "submenu item \(identifier) never became hittable")
        item.click()
    }

    func test_clearLastFiveMinutes_confirmsThenDeletesOnlyTheRecentItems() throws {
        launch(cacheSeed: false)
        showOverlay()
        XCTAssertTrue(card(containing: "Quarterly report draft").waitUntilExists(timeout: 5), "seeded clip missing")
        app.typeKey(.escape, modifierFlags: [])
        waitForNonExistence(overlay, timeout: 3, "the shelf should close before opening the status menu")

        try chooseClear("statusClearLast5")
        let confirm = element(AccessibilityID.clearConfirmDelete)
        if !confirm.waitUntilExists(timeout: 5) {
            try chooseClear("statusClearLast5")
        }
        XCTAssertTrue(confirm.waitUntilExists(timeout: 15), "no confirmation before deleting")
        capture("clear-confirmation", of: confirm.exists ? app.windows.firstMatch : nil)
        clickIgnoringInterruptions(confirm)

        showOverlay()
        XCTAssertFalse(card(containing: "Quarterly report draft").exists, "the newest item should be gone")
        XCTAssertTrue(
            card(containing: "Remember to renew the domain").waitUntilExists(timeout: 5),
            "older history must survive clearing the last five minutes"
        )
    }

    func test_cancellingTheConfirmation_deletesNothing() throws {
        launch()

        try chooseClear("statusClearAll")
        let cancel = element(AccessibilityID.clearConfirmCancel)
        XCTAssertTrue(cancel.waitUntilExists(timeout: 10), "no confirmation before deleting")
        clickIgnoringInterruptions(cancel)

        showOverlay()
        XCTAssertTrue(card(containing: "Quarterly report draft").exists)
        XCTAssertTrue(card(containing: "Remember to renew the domain").waitUntilExists(timeout: 5))
    }

    func test_clearAll_confirmedDeletesNonPinnedClipsAndPersistsAcrossRelaunch() throws {
        launch(cacheSeed: false)
        showOverlay()
        let pinnedTarget = card(containing: "Quarterly report draft")
        XCTAssertTrue(pinnedTarget.waitUntilExists(timeout: 5))
        pinnedTarget.rightClick()
        let pin = app.menuItems["Pin"].firstMatch
        XCTAssertTrue(pin.waitUntilExists(timeout: 5))
        pin.click()
        app.typeKey(.escape, modifierFlags: [])
        waitForNonExistence(overlay, timeout: 3)

        try chooseClear("statusClearAll")
        let confirm = element(AccessibilityID.clearConfirmDelete)
        XCTAssertTrue(confirm.waitUntilExists(timeout: 10), "no confirmation before deleting all")
        clickIgnoringInterruptions(confirm)

        showOverlay()
        XCTAssertTrue(
            waitForCondition(timeout: 5) { !self.card(containing: "Team lunch").exists },
            "unpinned clips must be removed by Clear All"
        )
        XCTAssertTrue(
            card(containing: "Quarterly report draft").exists,
            "pinned clip must survive Clear History -> All"
        )

        app.launchEnvironment["PESTO_UITEST_SEED"] = "empty"
        relaunch()
        showOverlay()
        XCTAssertFalse(card(containing: "Team lunch").exists, "Clear All must persist across relaunch")
        XCTAssertTrue(card(containing: "Quarterly report draft").exists, "pinned clip must survive relaunch")
    }
}
