// SPDX-License-Identifier: MIT
import XCTest

/// ADR 0094: a link keeps its page title beside the person's own, and a hidden secret keeps the name its owner gave it
/// while its value stays hidden.
final class CardTitlesUITests: PestoUITestCase {
    private func openShelf() {
        launch(seed: "titledClips", defaults: ["hasOnboarded": "true"])
        showOverlay()
    }

    private func spoken(_ card: XCUIElement) -> String {
        "\(card.label) | \((card.value as? String) ?? "")"
    }

    func test_aTitledLinkCard_saysItsTitleAndItsPageTitle() {
        openShelf()
        let link = card(containing: "developer.apple.com")
        XCTAssertTrue(link.waitUntilExists(timeout: 30))
        let said = spoken(link)
        XCTAssertTrue(said.contains("SwiftUI notes"), "the person's title is missing: \(said)")
        XCTAssertTrue(said.contains("View | Apple Developer Documentation"), "the page title is missing: \(said)")
        capture("titled-link-card")
    }

    func test_aHiddenTitledSecret_showsItsTitleAndNotItsValue() {
        openShelf()
        let secret = card(containing: "card number")
        XCTAssertTrue(secret.waitUntilExists(timeout: 30))
        let said = spoken(secret)
        XCTAssertTrue(said.contains("Work Visa"), "a secret's title is not hidden: \(said)")
        XCTAssertFalse(said.contains("4242 4242 4242"), "the value must stay hidden: \(said)")
        capture("titled-secret-card")
    }
}
