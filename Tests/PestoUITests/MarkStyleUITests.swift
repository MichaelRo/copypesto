// SPDX-License-Identifier: MIT
import XCTest

/// Color action (ADR 0015): coloring a text card Teal from its menu leaves the card saying it is colored teal.
final class MarkStyleUITests: PestoUITestCase {
    private let firstClip = "Remember to renew the domain"

    func test_whenACardIsColoredTeal_thenTheCardSaysColoredTeal() {
        launch(seed: "basic", defaults: ["hasOnboarded": "true"])
        showOverlay()
        let target = card(containing: firstClip)
        XCTAssertTrue(target.waitUntilExists(timeout: 30))
        target.rightClick()
        let tealDot = overlay.menus.firstMatch.buttons["mark-dot-teal"].firstMatch
        if tealDot.waitUntilExists(timeout: 5) {
            tealDot.click()
        } else {
            chooseMenuItem("Color", "Teal")
        }

        let colored = NSPredicate(format: "label CONTAINS[c] 'colored teal' OR value CONTAINS[c] 'colored teal'")
        XCTAssertTrue(
            cards.matching(colored).firstMatch.waitUntilExists(timeout: 5), "the card says it is colored teal"
        )
        capture("color-teal")
    }
}
