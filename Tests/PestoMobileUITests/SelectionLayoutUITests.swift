// SPDX-License-Identifier: MIT
import UIKit
import XCTest

/// Selection mode: Select All, the count and Done sit in the top bar and the bottom bar holds only action icons, so
/// nothing wraps or collapses on any iPhone width or text size (ADR 0015).
@MainActor
final class SelectionLayoutUITests: MobileUITestCase {
    private let barLabels = ["Copy All", "Move to Collection", "Color", "Privacy", "Pin", "Delete"]

    private func selectTwoTextClips(arguments: [String] = []) -> XCUIApplication {
        let app = launch(arguments: arguments)
        let isAccessibilitySize = arguments.contains { $0.contains("Accessibility") }
        waitForSeededClips(in: app, atLeast: isAccessibilitySize ? 2 : 4)
        element(MobileAccessibilityID.selectClipsButton, in: app).tap()
        cards(in: app).element(boundBy: 0).tap()
        cards(in: app).element(boundBy: 1).tap()
        return app
    }

    private func assertSelectionChromeFits(_ app: XCUIApplication) {
        let window = app.windows.firstMatch.frame
        let countLabel = app.staticTexts["2 clips selected"].firstMatch
        XCTAssertTrue(countLabel.waitForExistence(timeout: timeout), "the count exists")
        XCTAssertTrue(countLabel.isHittable, "the count label must be hittable")
        XCTAssertTrue(window.contains(countLabel.frame), "the count label must sit inside the window")
        XCTAssertFalse(app.staticTexts["…"].exists, "the count is not truncated to an ellipsis")
        let selectAll = app.buttons["Select All"].firstMatch
        XCTAssertTrue(selectAll.waitForExistence(timeout: timeout), "Select All is a button")
        XCTAssertLessThan(selectAll.frame.height, 60, "Select All stays on one line: \(selectAll.frame)")
        XCTAssertTrue(window.contains(selectAll.frame), "Select All is inside the window")
        XCTAssertTrue(app.buttons["Done"].firstMatch.exists, "Done ends the selection")
        for label in barLabels {
            let action = app.buttons[label].firstMatch
            XCTAssertTrue(action.waitForExistence(timeout: timeout), "\(label) is in the bar")
            XCTAssertTrue(action.isHittable, "\(label) is hittable: \(action.frame)")
            XCTAssertTrue(window.contains(action.frame), "\(label) is inside the window: \(action.frame)")
            XCTAssertGreaterThanOrEqual(action.frame.height, 44, "\(label) is at least 44 pt tall")
            XCTAssertGreaterThanOrEqual(action.frame.width, 44, "\(label) is at least 44 pt wide")
        }
        capture("selection-layout-\(Int(window.width))")
    }

    func test_whenTwoTextClipsAreSelected_thenEveryBarActionFitsAndSelectAllIsOneLine() {
        assertSelectionChromeFits(selectTwoTextClips())
    }

    func test_whenClipsArePicked_thenEachShowsItsPlaceAndTheNumbersCloseUp() {
        let app = launch()
        waitForSeededClips(in: app, atLeast: 4)
        element(MobileAccessibilityID.selectClipsButton, in: app).tap()
        XCTAssertFalse(app.buttons["Show"].exists, "a hidden clip's eye steps aside for the pick badge")
        let picked = [2, 0, 1, 3].map { cards(in: app).element(boundBy: $0) }
        picked.forEach { $0.tap() }
        XCTAssertTrue(app.staticTexts["4 clips selected"].waitForExistence(timeout: timeout))
        XCTAssertEqual(picked.map { $0.value as? String }, ["number 1", "number 2", "number 3", "number 4"])
        capture("selection-numbers")

        picked[0].tap()
        XCTAssertTrue(app.staticTexts["3 clips selected"].waitForExistence(timeout: timeout))
        XCTAssertEqual(picked.dropFirst().map { $0.value as? String }, ["number 1", "number 2", "number 3"])
    }

    func test_whenMoreThanNineClipsArePicked_thenTheWiderNumbersFitInDarkToo() {
        let app = launch(environment: [
            "PESTO_UITEST_EXTRA_CLIPS": "12", "PESTO_UITEST_DEFAULT_appearanceMode": "dark"
        ])
        waitForSeededClips(in: app, atLeast: 4)
        element(MobileAccessibilityID.selectClipsButton, in: app).tap()
        cards(in: app).element(boundBy: 1).tap()
        app.buttons["Select All"].firstMatch.tap()
        XCTAssertEqual(cards(in: app).element(boundBy: 1).value as? String, "number 1", "the first pick stays first")
        XCTAssertEqual(cards(in: app).element(boundBy: 0).value as? String, "number 2")
        capture("selection-numbers-dark")
        app.swipeUp()
        capture("selection-numbers-wide")
    }

    func test_whenTextIsAtAccessibilitySize_thenSelectionChromeStillFits() {
        let app = selectTwoTextClips(arguments: [
            "-UIPreferredContentSizeCategoryName", "UICTContentSizeCategoryAccessibilityL"
        ])
        assertSelectionChromeFits(app)
    }
}
