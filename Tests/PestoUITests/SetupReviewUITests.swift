// SPDX-License-Identifier: MIT
import XCTest

final class SetupReviewUITests: PestoUITestCase {
    private func openReview(defaults: [String: String]) {
        launch(defaults: ["hasOnboarded": "true"].merging(defaults) { $1 })
        send(.openSettings)
        XCTAssertTrue(settingsWindow.waitUntilExists(timeout: 10))
        element(AccessibilityID.settingsSidebar("General")).click()
        let button = element(AccessibilityID.setupReviewButton)
        XCTAssertTrue(button.waitUntilExists(timeout: 5), "no Review Your Setup row at the top of General")
        button.click()
    }

    /// Three skipped copies from other devices on two days, one of them today, in `UsageEvidence`'s stored shape.
    private var skippedCopiesEvidence: String {
        let calendar = Calendar.current
        let origin = calendar.startOfDay(for: Date(timeIntervalSinceReferenceDate: 0))
        let today = calendar.dateComponents([.day], from: origin, to: calendar.startOfDay(for: .now)).day ?? 0
        let days = #"[{"day":\#(today - 1),"count":2},{"day":\#(today),"count":3}]"#
        return #"{"counts":{"remoteCopySkipped":\#(days)},"seen":[]}"#
    }

    /// A Mac that skipped copies from other devices sees them first, with the count, and the switch turns them on.
    func test_whenCopiesWereSkipped_thenWorthALookOffersThem() {
        openReview(defaults: ["keepsRemoteCopies": "false", "usageEvidence": skippedCopiesEvidence])
        let sheet = element(AccessibilityID.setupReviewWorthALook)
        XCTAssertTrue(sheet.waitUntilExists(timeout: 5), "no Worth a look on a Mac that skipped copies")
        let row = element(AccessibilityID.setupChoice("remoteCopies"))
        XCTAssertTrue(row.waitUntilExists(timeout: 5))
        XCTAssertTrue(
            app.staticTexts["Pesto skipped 5 copies from your other devices in the past two weeks."].exists,
            "the evidence line is missing or worded differently"
        )
        capture("setup-review-worth-a-look", of: settingsWindow)
        row.click()
        XCTAssertTrue(app.staticTexts["Turned on."].waitUntilExists(timeout: 5), "a resolved row does not say so")
        element(AccessibilityID.setupReviewDone).click()
        XCTAssertFalse(element(AccessibilityID.setupReviewWorthALook).waitUntilExists(timeout: 2))
    }

    /// With nothing to look at, the sheet says so and lists every choice.
    func test_whenNothingNeedsALook_thenAllSet() {
        openReview(defaults: [:])
        XCTAssertTrue(element(AccessibilityID.setupReviewAllSet).waitUntilExists(timeout: 5))
        XCTAssertTrue(element(AccessibilityID.setupChoice("retention")).exists, "Everything else is not open")
        capture("setup-review-all-set", of: settingsWindow)
    }
}
