// SPDX-License-Identifier: MIT
import XCTest

final class HideContentsTests: PestoUITestCase {
    func test_hideClipContents_coversTheCardsAndShowBringsThemBack() {
        launch()
        showOverlay()
        let sample = card(containing: "Quarterly report")
        XCTAssertTrue(sample.waitUntilExists(timeout: 10))
        capture("cards-shown")

        send(.toggleHideContents)
        waitForNonExistence(sample, timeout: 5, "hiding contents must conceal clip text")
        capture("cards-hidden-for-sharing")

        send(.toggleHideContents)
        XCTAssertTrue(sample.waitUntilExists(timeout: 5), "showing contents must restore clip text")
        capture("cards-shown-again")
    }

    func test_aCoveredCardCanBeShownOnItsOwn_andIsHiddenAgainOnRequest() {
        launch()
        showOverlay()
        let firstSample = card(containing: "Quarterly report")
        let secondSample = card(containing: "Team lunch")
        XCTAssertTrue(firstSample.waitUntilExists(timeout: 10))
        XCTAssertTrue(secondSample.waitUntilExists(timeout: 5))

        send(.toggleHideContents)
        waitForNonExistence(firstSample, timeout: 5, "first card must be covered")
        waitForNonExistence(secondSample, timeout: 5, "second card must be covered")

        let card = cards.element(boundBy: 0)
        card.rightClick()
        XCTAssertTrue(app.menuItems["Show"].waitUntilExists(timeout: 5), "a covered card offers Show")
        app.menuItems["Show"].click()
        XCTAssertTrue(
            cards.element(boundBy: 0).label.contains("hidden") == false,
            "the revealed card should no longer say hidden"
        )
        XCTAssertFalse(secondSample.exists, "revealing one card must keep other cards covered")
        capture("one-card-shown-while-the-rest-are-hidden")

        card.rightClick()
        XCTAssertTrue(
            app.menuItems["Privacy"].waitUntilExists(timeout: 5),
            "a card shown by hand can be hidden again"
        )
        chooseMenuItem("Privacy", "Hide Again")
        XCTAssertTrue(
            cards.matching(NSPredicate(format: "label CONTAINS 'hidden'")).firstMatch.waitUntilExists(timeout: 5)
        )
        card.rightClick()
        XCTAssertTrue(
            app.menuItems["Show"].waitUntilExists(timeout: 5),
            "hidden again, the card offers Show once more"
        )
        app.typeKey(.escape, modifierFlags: [])
    }
}
