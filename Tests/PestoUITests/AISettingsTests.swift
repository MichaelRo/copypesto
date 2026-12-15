// SPDX-License-Identifier: MIT
import XCTest

final class AISettingsTests: PestoUITestCase {
    func test_generalPane_hasOneAppleIntelligenceSwitch_andNoApiKeyField() {
        launch(defaults: ["hasOnboarded": "true"])
        send(.openSettings)
        XCTAssertTrue(settingsWindow.waitUntilExists(timeout: 10))
        element(AccessibilityID.settingsSidebar("General")).click()

        let toggle = element(AccessibilityID.settingsChoice("appleIntelligence", "toggle"))
        XCTAssertTrue(toggle.waitUntilExists(timeout: 5), "no Apple Intelligence switch in General")
        XCTAssertFalse(settingsWindow.secureTextFields.firstMatch.exists, "there is no API key field any more")
        XCTAssertFalse(element(AccessibilityID.settingsSidebar("AI")).exists, "the AI pane should be gone")
        capture("settings-apple-intelligence", of: settingsWindow)
    }

    func test_switchingItOff_isReflectedInTheCardMenuAndSurvivesReopening() {
        launch(defaults: ["hasOnboarded": "true"], aiFixture: true)
        send(.openSettings)
        XCTAssertTrue(settingsWindow.waitUntilExists(timeout: 10))
        element(AccessibilityID.settingsSidebar("General")).click()

        let toggle = element(AccessibilityID.settingsChoice("appleIntelligence", "toggle"))
        XCTAssertTrue(toggle.waitUntilExists(timeout: 5))
        XCTAssertEqual(toggle.value as? Int, 1, "Apple Intelligence should start enabled")
        toggle.click()
        XCTAssertEqual(toggle.value as? Int, 0, "the switch should read off after clicking")
        settingsWindow.typeKey("w", modifierFlags: .command)

        showOverlay()
        let textCard = card(containing: "Quarterly report")
        XCTAssertTrue(textCard.waitUntilExists(timeout: 5))
        textCard.rightClick()
        let summarize = app.menuItems["Summarize"]
        XCTAssertTrue(summarize.waitUntilExists(timeout: 5))
        XCTAssertFalse(summarize.isEnabled, "AI actions must be disabled when Apple Intelligence is off")
        app.typeKey(.escape, modifierFlags: [])

        relaunch()
        send(.openSettings)
        XCTAssertTrue(settingsWindow.waitUntilExists(timeout: 10))
        element(AccessibilityID.settingsSidebar("General")).click()
        XCTAssertTrue(toggle.waitUntilExists(timeout: 5))
        XCTAssertEqual(toggle.value as? Int, 0, "Apple Intelligence off state must survive relaunch")
        settingsWindow.typeKey("w", modifierFlags: .command)

        showOverlay()
        XCTAssertTrue(textCard.waitUntilExists(timeout: 5))
        textCard.rightClick()
        XCTAssertTrue(summarize.waitUntilExists(timeout: 5))
        XCTAssertFalse(summarize.isEnabled, "AI actions must stay disabled after relaunch")
        app.typeKey(.escape, modifierFlags: [])
    }
}
