// SPDX-License-Identifier: MIT
import XCTest

final class PrivacyDashboardTests: PestoUITestCase {
    private func openPrivacy(
        pane: String = "Privacy", defaults: [String: String] = ["hasOnboarded": "true"]
    ) {
        launch(defaults: defaults)
        send(.openSettings)
        XCTAssertTrue(settingsWindow.waitUntilExists(timeout: 10))
        element(AccessibilityID.settingsSidebar(pane)).click()
    }

    private func fact(_ name: String) -> String {
        let item = element(AccessibilityID.privacyFact(name))
        return (item.value as? String) ?? item.label
    }

    func test_privacyOpensWithThePromise_andItsLines() {
        openPrivacy()
        XCTAssertTrue(element(AccessibilityID.privacyFact("net-clips")).waitUntilExists(timeout: 10), "no promise")
        for line in ["key", "net-ai", "net-updates", "net-backup"] {
            XCTAssertFalse(fact(line).isEmpty, "the promise has no \(line) line")
        }
        capture("settings-privacy", of: settingsWindow)
    }

    func test_clearEverything_cancelKeepsHistory() {
        openPrivacy(pane: "Data")
        element(AccessibilityID.clearEverythingButton).click()
        XCTAssertTrue(app.sheets.buttons["Cancel"].waitUntilExists(timeout: 5) || app.dialogs.buttons["Cancel"]
            .waitUntilExists(timeout: 2))
        (app.sheets.buttons["Cancel"].exists ? app.sheets.buttons["Cancel"] : app.dialogs.buttons["Cancel"]).click()

        send(.showOverlay)
        XCTAssertTrue(cards.firstMatch.waitUntilExists(timeout: 10), "cancelling must keep the history")
    }

    func test_clearEverything_confirmedWithAuthenticationEmptiesTheHistory() {
        openPrivacy(pane: "Data", defaults: ["hasOnboarded": "true", "uitestAuthenticationGranted": "true"])
        element(AccessibilityID.clearEverythingButton).click()
        let sheetConfirm = app.sheets.buttons["Clear Everything"]
        let dialogConfirm = app.dialogs.buttons["Clear Everything"]
        XCTAssertTrue(
            waitForCondition(timeout: 5) { sheetConfirm.exists || dialogConfirm.exists },
            "Clear Everything confirmation missing"
        )
        (sheetConfirm.exists ? sheetConfirm : dialogConfirm).click()
        waitForNonExistence(sheetConfirm.exists ? sheetConfirm : dialogConfirm, timeout: 5)

        send(.showOverlay)
        XCTAssertTrue(overlay.waitUntilExists(timeout: 10))
        XCTAssertTrue(waitForCondition(timeout: 5) { !self.cards.firstMatch.exists }, "the history should be empty")
    }
}

final class PrivacyWordingTests: PestoUITestCase {
    func test_thePromise_saysPlainlyWhatLeavesThisMac() {
        launch(defaults: ["hasOnboarded": "true"])
        send(.openSettings)
        XCTAssertTrue(settingsWindow.waitUntilExists(timeout: 10))
        element(AccessibilityID.settingsSidebar("Privacy")).click()

        func line(_ id: String) -> String {
            let item = element(AccessibilityID.privacyFact(id))
            _ = item.waitUntilExists(timeout: 5)
            return (item.value as? String) ?? item.label
        }
        XCTAssertTrue(line("net-updates").contains(PrivacyNetworkFacts.updates), line("net-updates"))
        XCTAssertTrue(line("net-clips").contains(PrivacyNetworkFacts.clips), line("net-clips"))
        XCTAssertTrue(line("net-ai").contains("Run on this Mac only"), line("net-ai"))
    }
}
