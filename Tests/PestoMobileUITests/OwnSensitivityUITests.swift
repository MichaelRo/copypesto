// SPDX-License-Identifier: MIT
import UIKit
import XCTest

/// A person's own Mark as Sensitive covers any clip in every filter mode, and a covered card names no app (ADR 0093,
/// ADR 0028).
@MainActor
final class OwnSensitivityUITests: MobileUITestCase {
    private var idiom: String {
        UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone"
    }

    func test_whenATextClipIsMarkedSensitiveFromTheDetailMenu_thenItIsCoveredEvenWithTheFilterOff() throws {
        try XCTSkipUnless(UIDevice.current.userInterfaceIdiom == .phone, "the iPhone pass")
        let app = launch(environment: ["PESTO_UITEST_DEFAULT_nsfwMode": "show"])
        let target = card(containing: "Packing list", in: app)
        XCTAssertTrue(target.waitForExistence(timeout: timeout))

        openDetail(of: target, in: app)
        let more = app.buttons["More"].firstMatch
        XCTAssertTrue(more.waitForExistence(timeout: timeout))
        more.tap()
        let mark = app.buttons["Mark as Sensitive"]
        XCTAssertTrue(mark.waitForExistence(timeout: timeout), "the detail offers Mark as Sensitive on plain text")
        mark.tap()
        app.buttons["Done"].firstMatch.tap()

        let show = element(MobileAccessibilityID.showSensitiveButton, in: app)
        XCTAssertTrue(show.waitForExistence(timeout: timeout), "the marked clip offers Show")
        XCTAssertFalse(card(containing: "Packing list", in: app).exists, "a covered card never says its text")
        capture("\(idiom)-marked-sensitive-filter-off")
    }

    func test_whenTheSceneIsCaptured_thenNoCoveredCardNamesAnApp() {
        let app = launch(environment: [
            "PESTO_UITEST_DEFAULT_screenSharingPrivacy": "true",
            "PESTO_UITEST_DEFAULT_uitestForcesSceneCapture": "true"
        ])
        let covered = cards(in: app)
        XCTAssertTrue(covered.firstMatch.waitForExistence(timeout: timeout))
        let apps = ["Safari", "Notes", "Xcode", "Terminal", "Mail", "Messages", "Slack", "Chrome"]
        for card in covered.allElementsBoundByIndex.prefix(8) {
            let words = [card.label, (card.value as? String) ?? ""].joined(separator: " ")
            for name in apps {
                XCTAssertFalse(words.contains(name), "a covered card names no app: \(words)")
            }
        }
        capture("\(idiom)-cover-no-app")
    }
}
