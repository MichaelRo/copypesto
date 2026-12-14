// SPDX-License-Identifier: MIT
import XCTest

/// Settings → Privacy → Learned from your choices (ADR 0093): Show on a text rule after Touch ID, a rule added by hand.
/// The authentication stub (`uitestAuthenticationGranted`) answers for Touch ID in UI-test mode.
final class LearnedRuleUITests: PestoUITestCase {
    private let clipText = "Remember to renew the domain"

    private func teachTextRule(authenticationGranted: Bool) {
        launch(seed: "basic", defaults: [
            "hasOnboarded": "true", "uitestAuthenticationGranted": authenticationGranted ? "true" : "false"
        ])
        showOverlay()
        let target = card(containing: clipText)
        XCTAssertTrue(target.waitUntilExists(timeout: 30))
        target.rightClick()
        chooseMenuItem("Privacy", "Treat as Secret")
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        send(.openSettings)
        XCTAssertTrue(settingsWindow.waitUntilExists(timeout: 10))
        element(AccessibilityID.settingsSidebar("Privacy")).click()
    }

    private func button(startingWith prefix: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH %@", prefix)).firstMatch
    }

    private func scrollToLearnedRules() -> Bool {
        let add = element(AccessibilityID.addLearnedRule)
        let scrollView = settingsWindow.scrollViews.allElementsBoundByIndex
            .max(by: { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height })
            ?? settingsWindow.scrollViews.firstMatch
        for _ in 0..<12 where !add.exists || !add.isHittable {
            scrollView.scroll(byDeltaX: 0, deltaY: -400)
        }
        return add.waitUntilExists(timeout: 5)
    }

    private func clickWhenVisible(_ target: XCUIElement) {
        let scrollView = settingsWindow.scrollViews.allElementsBoundByIndex
            .max(by: { $0.frame.width * $0.frame.height < $1.frame.width * $1.frame.height })
            ?? settingsWindow.scrollViews.firstMatch
        for _ in 0..<6 where !target.isHittable {
            scrollView.scroll(byDeltaX: 0, deltaY: -300)
        }
        target.click()
    }

    func test_whenShowingATextRuleAfterAuthentication_thenItsTextAppearsUntilHide() {
        teachTextRule(authenticationGranted: true)
        XCTAssertTrue(scrollToLearnedRules())
        let show = button(startingWith: "settings-show-learned-")
        XCTAssertTrue(show.waitUntilExists(timeout: 10), "a text rule offers Show")

        clickWhenVisible(show)

        let text = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", "settings-learned-text-")).firstMatch
        XCTAssertTrue(text.waitUntilExists(timeout: 10))
        XCTAssertTrue(
            ((text.value as? String) ?? text.label).contains(clipText), "Show reads the text from the live history"
        )
        XCTAssertTrue(button(startingWith: "settings-learned-in-history-").exists)
        capture("learned-rule-shown", of: settingsWindow)

        clickWhenVisible(button(startingWith: "settings-show-learned-"))
        XCTAssertFalse(text.waitUntilExists(timeout: 2), "Hide puts the text away")
    }

    func test_whenAuthenticationIsRefused_thenTheTextStaysHidden() {
        teachTextRule(authenticationGranted: false)
        XCTAssertTrue(scrollToLearnedRules())
        let show = button(startingWith: "settings-show-learned-")
        XCTAssertTrue(show.waitUntilExists(timeout: 10))

        clickWhenVisible(show)
        RunLoop.current.run(until: Date().addingTimeInterval(2))

        let text = app.descendants(matching: .any)
            .matching(NSPredicate(format: "identifier BEGINSWITH %@", "settings-learned-text-")).firstMatch
        XCTAssertFalse(text.exists, "nothing is shown without Touch ID or the password")
    }

    func test_whenAddingAnAppRuleByHand_thenItIsListedAsAlwaysCovered() {
        launch(seed: "basic", defaults: ["hasOnboarded": "true"])
        send(.openSettings)
        XCTAssertTrue(settingsWindow.waitUntilExists(timeout: 10))
        element(AccessibilityID.settingsSidebar("Privacy")).click()
        XCTAssertTrue(scrollToLearnedRules())

        clickWhenVisible(element(AccessibilityID.addLearnedRule))
        let sheet = settingsWindow.sheets.firstMatch
        XCTAssertTrue(sheet.waitUntilExists(timeout: 5))
        let kind = sheet.descendants(matching: .any)
            .matching(NSPredicate(format: "label == %@", "App")).firstMatch
        XCTAssertTrue(kind.waitUntilExists(timeout: 5))
        kind.click()
        let field = element(AccessibilityID.learnedRuleBundleID)
        XCTAssertTrue(field.waitUntilExists(timeout: 5))
        field.click()
        field.typeText("com.example.chat")
        element(AccessibilityID.learnedRuleAddConfirm).click()

        let row = app.descendants(matching: .any)
            .matching(NSPredicate(format: "label CONTAINS %@", "com.example.chat")).firstMatch
        XCTAssertTrue(row.waitUntilExists(timeout: 5), "the app rule is listed")
        XCTAssertTrue(
            app.descendants(matching: .any)
                .matching(NSPredicate(format: "label CONTAINS %@", "Always covered")).firstMatch.exists
        )
        capture("learned-rule-app-added", of: settingsWindow)
    }
}
