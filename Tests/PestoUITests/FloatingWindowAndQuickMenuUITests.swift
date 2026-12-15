// SPDX-License-Identifier: MIT
import XCTest

final class FloatingWindowAndQuickMenuUITests: PestoUITestCase {
    func test_whenPinnedWindowIsToggled_thenFloatingWindowShowsClipsAndClickingCopies() {
        launch(defaults: ["hasOnboarded": "true"])
        send(.togglePinnedWindow)

        let pinned = element(AccessibilityID.pinnedPanel)
        XCTAssertTrue(pinned.waitUntilExists(timeout: 15), "floating pinned window opens")

        let target = pinned.descendants(matching: .any)
            .matching(identifier: "clipboard-card")
            .matching(NSPredicate(format: "label CONTAINS[c] %@", "Quarterly report draft"))
            .firstMatch
        XCTAssertTrue(target.waitUntilExists(timeout: 10), "floating window displays seeded clips")
        target.click()

        XCTAssertTrue(
            waitForPaste(count: 1, timeout: 5).first?.contains("Quarterly report draft") == true,
            "clicking a card in the floating window copies it"
        )
        XCTAssertTrue(pinned.exists, "floating window stays open after clicking a card")

        send(.togglePinnedWindow)
        waitForNonExistence(pinned, timeout: 5, "toggling again closes the floating window")
    }
}
