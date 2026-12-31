// SPDX-License-Identifier: MIT
import XCTest

@MainActor
final class SettingsAndPrivacyFlowsUITests: MobileUITestCase {
    private func openSettings(afterLaunch page: String, in app: XCUIApplication) {
        XCTAssertTrue(element(MobileAccessibilityID.clipCard, in: app).waitForExistence(timeout: timeout))
        openSettings(page, in: app)
    }

    private func scrollTo(_ target: XCUIElement, in app: XCUIApplication) {
        for _ in 0..<8 where !target.isHittable {
            app.swipeUp()
        }
        XCTAssertTrue(target.waitForExistence(timeout: timeout))
    }

    func test_whenIPhoneSettingsScrolls_thenEverySectionCanBeReached() throws {
        try XCTSkipIf(UIDevice.current.userInterfaceIdiom == .pad, "the iPad shows a page a row")
        let app = launch()
        openSettings(afterLaunch: "appearance", in: app)
        let last = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH 'Version '")).firstMatch

        capture("iphone-settings-0")
        for screen in 1...8 where !last.isHittable {
            app.swipeUp()
            capture("iphone-settings-\(screen)")
        }

        XCTAssertTrue(last.isHittable, "the version line ends the list")
    }

    func test_whenOpeningInsights_thenInsightsViewRenders() {
        let app = launch()
        openSettings(afterLaunch: "data", in: app)
        let insights = element(MobileAccessibilityID.insightsButton, in: app)
        scrollTo(insights, in: app)
        insights.tap()
        XCTAssertTrue(element(MobileAccessibilityID.insightsView, in: app).waitForExistence(timeout: timeout))
    }

    func test_whenManagingLearnedRules_thenAddingAndForgettingWorks() {
        let app = launch()
        openSettings(afterLaunch: "privacy", in: app)
        let learnedButton = element(MobileAccessibilityID.learnedRulesButton, in: app)
        scrollTo(learnedButton, in: app)
        learnedButton.tap()

        let learnsToggle = element(MobileAccessibilityID.learnsFromChoicesToggle, in: app)
        XCTAssertTrue(learnsToggle.waitForExistence(timeout: timeout))
        learnsToggle.tap()
        learnsToggle.tap()

        let addRule = element(MobileAccessibilityID.addLearnedRule, in: app)
        scrollTo(addRule, in: app)
        addRule.tap()

        let siteField = element(MobileAccessibilityID.learnedRuleSite, in: app)
        XCTAssertTrue(siteField.waitForExistence(timeout: timeout))
        siteField.tap()
        siteField.typeText("vault.example.com")

        let confirm = element(MobileAccessibilityID.learnedRuleAddConfirm, in: app)
        XCTAssertTrue(confirm.waitForExistence(timeout: timeout))
        confirm.tap()

        XCTAssertTrue(
            app.staticTexts.matching(NSPredicate(format: "label CONTAINS %@", "vault.example.com"))
                .firstMatch.waitForExistence(timeout: timeout)
        )

        let forgetAll = element(MobileAccessibilityID.forgetAllLearnedRules, in: app)
        scrollTo(forgetAll, in: app)
        forgetAll.tap()
        let dialogForget = app.sheets.buttons["Forget All"].firstMatch
        if dialogForget.waitForExistence(timeout: 3) {
            dialogForget.tap()
        } else {
            let buttons = app.buttons.matching(NSPredicate(format: "label == %@", "Forget All"))
            XCTAssertGreaterThan(buttons.count, 1)
            buttons.element(boundBy: buttons.count - 1).tap()
        }

        XCTAssertTrue(app.staticTexts["Nothing learned yet."].waitForExistence(timeout: timeout))
    }

    func test_whenTogglingIntegrationSettings_thenControlsRespondCleanly() {
        let app = launch()
        openSettings(afterLaunch: "history", in: app)

        func toggleValue(_ element: XCUIElement) -> String? {
            (element.value as? String) ?? (element.switches.firstMatch.value as? String)
        }

        let addsCopies = element(MobileAccessibilityID.addsCopiesToggle, in: app)
        scrollTo(addsCopies, in: app)
        let addsBefore = toggleValue(addsCopies)
        addsCopies.tap()
        if toggleValue(addsCopies) == addsBefore { addsCopies.switches.firstMatch.tap() }
        XCTAssertNotEqual(toggleValue(addsCopies), addsBefore, "addsCopiesToggle should flip value")

        showSettingsPage("privacy", in: app)
        let linkPreviews = element(MobileAccessibilityID.linkPreviewsToggle, in: app)
        scrollTo(linkPreviews, in: app)
        let linkBefore = toggleValue(linkPreviews)
        linkPreviews.tap()
        if toggleValue(linkPreviews) == linkBefore { linkPreviews.switches.firstMatch.tap() }
        XCTAssertNotEqual(toggleValue(linkPreviews), linkBefore, "linkPreviewsToggle should flip value")

        let widgets = element(MobileAccessibilityID.widgetsToggle, in: app)
        scrollTo(widgets, in: app)
        XCTAssertTrue(widgets.exists)
        let widgetsBefore = toggleValue(widgets)
        widgets.tap()
        if toggleValue(widgets) == widgetsBefore { widgets.switches.firstMatch.tap() }
        XCTAssertNotEqual(toggleValue(widgets), widgetsBefore, "widgetsToggle should flip value")
    }

    func test_whenAShorterHistoryIsChosen_thenDeleteDeletes() {
        let app = launch(environment: ["PESTO_UITEST_OLD_CLIP": "1"])
        let oldClip = card(containing: "from last week", in: app)
        // The recycled grid only realizes the cards on screen, and the oldest clip sits at the bottom.
        let grid = element(MobileAccessibilityID.clipGrid, in: app)
        XCTAssertTrue(grid.waitForExistence(timeout: timeout))
        for _ in 0..<4 where !oldClip.exists {
            grid.swipeUp()
        }
        XCTAssertTrue(oldClip.waitForExistence(timeout: timeout))
        openSettings("history", in: app)
        let picker = element(MobileAccessibilityID.retentionAgePicker, in: app)
        scrollTo(picker, in: app)
        picker.tap()
        let day = app.buttons["1 day"].firstMatch
        XCTAssertTrue(day.waitForExistence(timeout: timeout))
        day.tap()

        let delete = app.buttons["Delete"].firstMatch
        XCTAssertTrue(delete.waitForExistence(timeout: timeout), "the question names what goes")
        capture("settings-retention-question")
        delete.tap()

        XCTAssertTrue(waitForCondition(timeout: timeout) {
            picker.label.contains("1 day") || (picker.value as? String ?? "").contains("1 day")
        }, "the new limit is kept")
        tapDone(in: app)
        XCTAssertTrue(card(containing: "from last week", in: app).waitForNonExistence(timeout: timeout))
    }

    func test_whenTheExportRowScrollsAway_thenTheFileIsStillShared() {
        let app = launch()
        openSettings(afterLaunch: "data", in: app)
        let export = element(MobileAccessibilityID.exportHistoryButton, in: app)
        scrollTo(export, in: app)
        export.tap()

        let share = element("ActivityListView", in: app)
        XCTAssertTrue(share.waitForExistence(timeout: timeout))
        capture("settings-export-share")
    }

    func test_whenAKeyboardLinkArrivesTwice_thenItsPageOpensBothTimes() throws {
        let app = launch()
        openSettings(afterLaunch: "data", in: app)
        let link = try XCTUnwrap(URL(string: "pesto://settings/keyboard"))
        let collections = element(MobileAccessibilityID.keyboardCollectionsButton, in: app)

        app.open(link)
        XCTAssertTrue(collections.waitForExistence(timeout: timeout))
        scrollTo(collections, in: app)
        collections.tap()
        XCTAssertTrue(collections.waitForNonExistence(timeout: timeout), "a page opened on top")

        app.open(link)
        XCTAssertTrue(collections.waitForExistence(timeout: timeout), "the same link works again")
    }
}
