// SPDX-License-Identifier: MIT
import UIKit
import XCTest

/// A person's own Mark as Sensitive covers any clip in every filter mode, and a covered card names no app (ADR 0003).
@MainActor
final class OwnSensitivityUITests: MobileUITestCase {
    private var idiom: String {
        UIDevice.current.userInterfaceIdiom == .pad ? "ipad" : "iphone"
    }

    func test_whenATextClipIsMarkedSensitiveFromTheDetailMenu_thenItIsCoveredEvenWithTheFilterOff() {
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
        if UIDevice.current.userInterfaceIdiom == .phone {
            app.buttons["Done"].firstMatch.tap()
        }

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

    func test_whenSensitiveCardIsBlurred_thenCardMenuAddsTitleAndMarksNotSensitiveWithoutShowing() {
        let app = launch(environment: ["PESTO_UITEST_DEFAULT_nsfwMode": "show"])
        waitForSeededClips(in: app)
        let target = card(containing: "Packing list", in: app)
        XCTAssertTrue(target.waitForExistence(timeout: timeout))

        chooseContextMenuItem("Privacy", "Mark as Sensitive", on: target, in: app)
        let show = element(MobileAccessibilityID.showSensitiveButton, in: app)
        XCTAssertTrue(show.waitForExistence(timeout: timeout), "the marked clip is blurred")
        XCTAssertFalse(card(containing: "Packing list", in: app).exists, "content stays hidden while blurred")

        let blurredCard = cards(in: app).matching(NSPredicate(format: "label CONTAINS[c] 'Hidden'")).firstMatch
        XCTAssertTrue(blurredCard.waitForExistence(timeout: timeout))

        chooseContextMenuItem("Add Title", on: blurredCard, in: app)
        let titleField = app.alerts.textFields["Title"].firstMatch
        XCTAssertTrue(titleField.waitForExistence(timeout: timeout), "Add Title alert opens for a blurred clip")
        titleField.typeText("Travel checklist")
        app.alerts.buttons["Save"].firstMatch.tap()

        let titledBlurred = card(containing: "Travel checklist", in: app)
        XCTAssertTrue(
            titledBlurred.waitForExistence(timeout: timeout),
            "user-added title appears on the blurred sensitive card"
        )
        XCTAssertFalse(card(containing: "Packing list", in: app).exists, "content remains hidden after adding title")

        chooseContextMenuItem("Privacy", "Mark as Not Sensitive", on: titledBlurred, in: app)
        XCTAssertTrue(
            show.waitForNonExistence(timeout: timeout),
            "Mark as Not Sensitive removes the sensitive cover directly without showing first"
        )
        let unblurred = card(containing: "Travel checklist", in: app)
        XCTAssertTrue(unblurred.waitForExistence(timeout: timeout), "user-added title stays on the unblurred card")
        XCTAssertFalse(unblurred.label.localizedCaseInsensitiveContains("Hidden"), "card is no longer hidden")
    }
}
