// SPDX-License-Identifier: MIT
import XCTest

/// The iPad's Settings: a full-size sheet with its sections in a sidebar.
@MainActor
final class PadSettingsUITests: MobileUITestCase {
    private static let pages = [
        "appearance", "history", "privacy", "devices", "keyboard", "snippets", "data", "support"
    ]

    func test_whenEachRowIsChosen_thenItsPageOpensAndDoneStaysInReach() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "the iPhone shows one list")
        let app = launch()
        XCTAssertTrue(element(MobileAccessibilityID.clipCard, in: app).waitForExistence(timeout: timeout))
        openSettings("appearance", in: app)

        for page in Self.pages {
            showSettingsPage(page, in: app)
            XCTAssertTrue(app.buttons["Done"].firstMatch.waitForExistence(timeout: timeout), page)
            capture("ipad-settings-\(page)")
        }

        showSettingsPage("data", in: app)
        element(MobileAccessibilityID.backupSettingsButton, in: app).tap()
        XCTAssertTrue(element(MobileAccessibilityID.backUpNowButton, in: app).waitForExistence(timeout: timeout))
        XCTAssertTrue(app.buttons["Done"].firstMatch.isHittable, "a deeper page keeps the way out")
        XCTAssertTrue(element(MobileAccessibilityID.settingsPage("privacy"), in: app).isHittable)
        capture("ipad-settings-backup")
    }

    func test_whenSettingsOpens_thenTheSheetIsWideEnoughForItsSidebar() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .pad, "the iPhone shows one list")
        let app = launch()
        XCTAssertTrue(element(MobileAccessibilityID.clipCard, in: app).waitForExistence(timeout: timeout))
        openSettings("privacy", in: app)

        let lock = app.switches[MobileAccessibilityID.historyLockToggle].firstMatch
        XCTAssertTrue(lock.waitForExistence(timeout: timeout))
        let row = element(MobileAccessibilityID.settingsPage("privacy"), in: app)
        XCTAssertGreaterThan(lock.frame.minX, row.frame.maxX, "the page is beside the list, not over it")
    }
}
