// SPDX-License-Identifier: MIT
import XCTest

final class ExclusionAndRetentionTests: PestoUITestCase {
    private func openPane(_ pane: String, authenticationGranted: Bool = false) {
        launch(defaults: [
            "hasOnboarded": "true",
            "uitestAuthenticationGranted": authenticationGranted ? "true" : "false"
        ])
        send(.openSettings)
        XCTAssertTrue(settingsWindow.waitUntilExists(timeout: 10))
        element(AccessibilityID.settingsSidebar(pane)).click()
    }

    func test_anAppYouAdd_canBeRemovedAgain() {
        openPane("Privacy")
        let add = element(AccessibilityID.addExcludedAppButton)
        XCTAssertTrue(add.waitUntilExists(timeout: 5), "there is no Add App control")
        add.click()
        let enterBundleID = app.menuItems["Enter Bundle ID\u{2026}"]
        XCTAssertTrue(enterBundleID.waitUntilExists(timeout: 5), "Enter Bundle ID menu item missing")
        enterBundleID.click()
        let field = app.sheets.firstMatch.textFields.firstMatch
        XCTAssertTrue(field.waitUntilExists(timeout: 5), "the bundle ID prompt has no text field")
        field.click()
        field.typeText("com.example.scratch")
        app.sheets.firstMatch.buttons["Add"].click()

        let remove = element(AccessibilityID.removeExcludedApp("com.example.scratch"))
        XCTAssertTrue(remove.waitUntilExists(timeout: 5), "the added app has no Remove button")
        XCTAssertTrue(
            settingsWindow.staticTexts["Not installed"].exists, "an app that is not installed should say so"
        )
        remove.click()

        XCTAssertFalse(remove.waitForNonExistence(timeout: 5) == false, "the app was not removed")
    }

    func test_aBuiltInPasswordManager_staysExcludedWhenAuthenticationIsRefused() {
        openPane("Privacy")
        let allow = element(AccessibilityID.allowExclusion("com.1password.1password"))
        XCTAssertTrue(allow.waitUntilExists(timeout: 5))
        allow.click()
        let for1Hour = app.menuItems["For 1 hour"]
        XCTAssertTrue(for1Hour.waitUntilExists(timeout: 5), "For 1 hour menu item missing")
        for1Hour.click()

        let stop = element(AccessibilityID.revokeExclusionAllowance("com.1password.1password"))
        waitForNonExistence(stop, timeout: 3, "an allowance started without authentication")
        XCTAssertTrue(allow.exists)
    }

    func test_aBuiltInPasswordManager_canBeAllowed_andStoppedAgain() {
        openPane("Privacy", authenticationGranted: true)
        let allow = element(AccessibilityID.allowExclusion("com.1password.1password"))
        XCTAssertTrue(allow.waitUntilExists(timeout: 5), "1Password has no Allow control")
        allow.click()
        let for1Hour = app.menuItems["For 1 hour"]
        XCTAssertTrue(for1Hour.waitUntilExists(timeout: 5), "For 1 hour menu item missing")
        for1Hour.click()

        let stop = element(AccessibilityID.revokeExclusionAllowance("com.1password.1password"))
        XCTAssertTrue(stop.waitUntilExists(timeout: 10), "the allowance did not start")
        capture("settings-exclusion-allowed", of: settingsWindow)
        stop.click()

        XCTAssertTrue(allow.waitUntilExists(timeout: 5), "stopping the allowance did not restore the exclusion")
    }

    func test_historyPickers_offerForever() {
        openPane("Data")
        let age = element(AccessibilityID.settingsChoice("retention", "age"))
        XCTAssertTrue(age.waitUntilExists(timeout: 5), "no age picker for history")
        age.click()
        XCTAssertTrue(app.menuItems["Forever"].waitUntilExists(timeout: 5), "Forever is not offered")
        app.menuItems["Forever"].click()
        XCTAssertTrue(element(AccessibilityID.settingsChoice("retention", "count")).exists, "no count picker")
    }

    func test_theAllowMenu_offersEveryLength() {
        openPane("Privacy")
        let allow = element(AccessibilityID.allowExclusion("com.1password.1password"))
        XCTAssertTrue(allow.waitUntilExists(timeout: 5))
        allow.click()

        for length in ["For 15 minutes", "For 1 hour", "For 4 hours", "Until Pesto quits"] {
            XCTAssertTrue(app.menuItems[length].waitUntilExists(timeout: 5), "\(length) is not offered")
        }
    }

    func test_aPasswordManagerRow_doesNotNeedASeparateKeepSwitchOrLengthSetting() {
        openPane("Privacy")
        XCTAssertTrue(element(AccessibilityID.allowExclusion("com.1password.1password")).waitUntilExists(timeout: 5))
        XCTAssertFalse(settingsWindow.switches["Also keep what an allowed app hides, such as passwords"].exists)
        XCTAssertFalse(settingsWindow.staticTexts["Allow a password manager for"].exists)
    }
}
