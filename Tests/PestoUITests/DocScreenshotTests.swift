// SPDX-License-Identifier: MIT
import XCTest

/// The pictures in the README, docs and website: the real app, pesto-themed sample clips with two collections that
/// each have an icon and a colour of their own, over the branded backdrop so
/// the glass never shows the capture Mac's desktop.
/// `scripts/export-doc-images.sh`
/// copies them out of the newest `scripts/verify.sh` run.
final class DocScreenshotTests: PestoUITestCase {
    private func showShelf(mode: String, surface: String = "solid", library: [String: String] = [:]) {
        launch(
            seed: "marketing",
            defaults: ["hasOnboarded": "true", "appearanceMode": mode, "shelfSurface": surface],
            backdrop: "plain",
            extraEnvironment: library
        )
        showOverlay()
        XCTAssertTrue(cards.firstMatch.waitUntilExists(timeout: 10))
        parkPointer()
    }

    func test_shelf_dark() {
        showShelf(mode: "dark")
        capture("showcase-dark")
    }

    func test_shelf_light() {
        showShelf(mode: "light")
        capture("showcase-light")
    }

    /// ADR 0013: the shelf on Glass, for the Shelf surface paragraph of the guide. The other pictures show the default.
    func test_shelf_glass() {
        showShelf(mode: "light", surface: "glass")
        capture("showcase-glass")
    }

    func test_search() {
        showShelf(mode: "dark", library: ["PESTO_UITEST_READ_PICTURES": "1"])
        element(AccessibilityID.searchButton).click()
        let field = element(AccessibilityID.searchField)
        XCTAssertTrue(field.waitUntilExists(timeout: 5))
        app.typeText("gate")
        XCTAssertTrue(card(containing: "Gate B7").waitUntilExists(timeout: 5))
        XCTAssertTrue(card(containing: "GATE B7").waitUntilExists(timeout: 20), "the words in the picture are not read")
        capture("showcase-search")
    }

    func test_askPesto() {
        showShelf(mode: "dark")
        element(AccessibilityID.searchButton).click()
        XCTAssertTrue(element(AccessibilityID.searchField).waitUntilExists(timeout: 5))
        app.typeText("links from last week")
        let ask = element(AccessibilityID.askButton)
        XCTAssertTrue(ask.waitUntilExists(timeout: 5))
        ask.click()
        XCTAssertTrue(cards.firstMatch.waitUntilExists(timeout: 10))
        capture("showcase-ask")
    }

    func test_collections() {
        showShelf(mode: "dark")
        let chip = element(AccessibilityID.collectionChip("Dinner"))
        XCTAssertTrue(chip.waitUntilExists(timeout: 10), "the seeded collection has no chip")
        chip.click()
        XCTAssertTrue(card(containing: "Bring the basil").waitUntilExists(timeout: 5), "the collection shows no clips")
        parkPointer()
        capture("showcase-collections")
    }

    func test_settingsCollections() {
        launch(seed: "marketing", defaults: ["hasOnboarded": "true", "appearanceMode": "dark"])
        send(.openSettings)
        XCTAssertTrue(settingsWindow.waitUntilExists(timeout: 10))
        element(AccessibilityID.settingsSidebar("Collections")).click()
        XCTAssertTrue(
            settingsWindow.buttons.matching(NSPredicate(format: "label BEGINSWITH %@", "Dinner")).firstMatch
                .waitUntilExists(timeout: 10),
            "no collection listed"
        )
        capture("showcase-settings-collections", of: settingsWindow)
    }

    func test_sensitiveCard() {
        showShelf(mode: "dark", library: [
            "PESTO_UITEST_MARKETING_OPENING": "storeSet", "PESTO_UITEST_MARKETING_SCENE": "secrets"
        ])
        let maskedCard = card(containing: "4242")
        XCTAssertTrue(maskedCard.waitUntilExists(timeout: 5))
        XCTAssertFalse(maskedCard.label.contains("4242 4242 4242 4242"))
        XCTAssertTrue(maskedCard.frame.intersects(overlay.frame))
        capture("showcase-sensitive")
    }

    /// The Mac behind the iPhone in the App Store picture about sync: the same week-old clips as on the phone.
    func test_syncedShelf() {
        launch(
            seed: "marketing",
            defaults: [
                "hasOnboarded": "true", "cardSize": "large", "accentColorHex": "brand", "appearanceMode": "light",
                "appTheme": "basil"
            ],
            backdrop: "plain",
            extraEnvironment: [
                "PESTO_UITEST_MARKETING_OPENING": "storeSet", "PESTO_UITEST_MARKETING_SCENE": "synced",
                "PESTO_UITEST_READ_PICTURES": "1"
            ]
        )
        showOverlay()
        XCTAssertTrue(cards.firstMatch.waitUntilExists(timeout: 10))
        parkPointer()
        RunLoop.current.run(until: Date().addingTimeInterval(2))
        capture("showcase-synced")
    }

    /// The guide's most-seen pictures come as a pair, light and dark, so a reader sees the one that matches their page
    /// (the website swaps them by the reader's appearance). The three Settings panes are named `<pane>-light` and
    /// `<pane>-dark`; the shelf pair is `shelf-light` and `shelf-dark`.
    func test_settingsPanes_inBothModes() {
        for mode in ["light", "dark"] {
            if mode == "dark" { app.terminate() }
            launch(
                seed: "marketing", defaults: ["hasOnboarded": "true", "appearanceMode": mode],
                extraEnvironment: ["PESTO_UITEST_MENUBAR_ROOM": "1"]
            )
            send(.openSettings)
            XCTAssertTrue(settingsWindow.waitUntilExists(timeout: 10))
            for pane in ["General", "Appearance", "Privacy"] {
                element(AccessibilityID.settingsSidebar(pane)).click()
                RunLoop.current.run(until: Date().addingTimeInterval(1))
                capture("settingspane-\(pane.lowercased())-\(mode)", of: settingsWindow)
            }
        }
    }
}
