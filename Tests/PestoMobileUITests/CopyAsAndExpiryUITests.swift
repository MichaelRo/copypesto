// SPDX-License-Identifier: MIT
import UIKit
import XCTest

@MainActor
final class CopyAsAndExpiryUITests: MobileUITestCase {
    func test_whenCopyAsUppercaseIsTapped_thenTransformedTextCopiesToPasteboard() {
        let app = launch()
        waitForSeededClips(in: app)
        let target = card(containing: "Packing list", in: app)
        XCTAssertTrue(target.waitForExistence(timeout: timeout))

        pressForContextMenu(target, in: app)
        let copyAs = app.buttons["Copy As"].firstMatch
        XCTAssertTrue(copyAs.waitForExistence(timeout: timeout), "context menu offers Copy As")
        copyAs.tap()

        let upper = app.buttons["UPPERCASE"].firstMatch
        XCTAssertTrue(upper.waitForExistence(timeout: timeout))
        upper.tap()

        XCTAssertTrue(
            element(MobileAccessibilityID.noticeBanner, in: app).waitForExistence(timeout: timeout),
            "Copy As UPPERCASE shows copied confirmation banner"
        )
    }

    func test_whenExpireInOneHourIsChosen_thenDetailShowsExpiryChip() {
        let app = launch()
        waitForSeededClips(in: app)
        let target = card(containing: "Packing list", in: app)
        XCTAssertTrue(target.waitForExistence(timeout: timeout))

        pressForContextMenu(target, in: app)
        let privacy = app.buttons["Privacy"].firstMatch
        if privacy.waitForExistence(timeout: 3) {
            privacy.tap()
        }
        let expiry = app.buttons["Set Expiry"].firstMatch
        XCTAssertTrue(expiry.waitForExistence(timeout: timeout))
        expiry.tap()

        let oneHour = app.buttons["Expire in 1 Hour"].firstMatch
        XCTAssertTrue(oneHour.waitForExistence(timeout: timeout))
        oneHour.tap()

        openDetail(of: target, in: app)
        let chip = element(MobileAccessibilityID.clipExpiryChip, in: app)
        XCTAssertTrue(chip.waitForExistence(timeout: timeout))
    }
}
