// SPDX-License-Identifier: MIT
import XCTest

/// Mark style (ADR 0095): choosing Tint in Appearance, then marking a text card Teal from its menu, leaves the card
/// saying it is marked teal.
final class MarkStyleUITests: PestoUITestCase {
    private let firstClip = "Remember to renew the domain"

    func test_whenMarkStyleIsTintAndACardIsMarkedTeal_thenTheCardSaysMarkedTeal() {
        launch(seed: "basic", defaults: ["hasOnboarded": "true"])
        send(.openSettings)
        XCTAssertTrue(settingsWindow.waitUntilExists(timeout: 10))
        element(AccessibilityID.settingsSidebar("Appearance")).click()
        let tint = settingsWindow.radioButtons["Tint"].firstMatch
        XCTAssertTrue(tint.waitUntilExists(timeout: 5), "Appearance offers the Tint mark style")
        let markStyle = settingsWindow.staticTexts["Mark style"].firstMatch
        XCTAssertTrue(markStyle.exists)
        XCTAssertLessThan(abs(markStyle.frame.midY - tint.frame.midY), 8)
        tint.click()
        capture("settings-mark-style-tint", of: settingsWindow)
        settingsWindow.typeKey("w", modifierFlags: .command)

        showOverlay()
        let target = card(containing: firstClip)
        XCTAssertTrue(target.waitUntilExists(timeout: 30))
        target.rightClick()
        chooseMenuItem("Mark", "Teal")

        let marked = NSPredicate(format: "label CONTAINS[c] 'marked teal' OR value CONTAINS[c] 'marked teal'")
        XCTAssertTrue(
            cards.matching(marked).firstMatch.waitUntilExists(timeout: 5), "the card says it is marked teal"
        )
        capture("mark-style-tint-teal")
    }
}
