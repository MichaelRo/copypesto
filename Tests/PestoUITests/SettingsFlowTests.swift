// SPDX-License-Identifier: MIT
import XCTest

final class SettingsFlowTests: PestoUITestCase {
    func test_everySettingsPane_opens() {
        launch()
        send(.openSettings)
        XCTAssertTrue(settingsWindow.waitUntilExists(timeout: 10), "Settings window did not open")

        for section in [
            "General",
            "Appearance",
            "Privacy",
            "Collections",
            "Snippets",
            "Data"
        ] {
            let row = element(AccessibilityID.settingsSidebar(section))
            XCTAssertTrue(row.waitUntilExists(timeout: 5), "sidebar row \(section) missing")
            row.click()
            RunLoop.current.run(until: Date().addingTimeInterval(0.6))
            XCTAssertTrue(settingsWindow.exists, "Settings closed while opening \(section)")
            capture("settings-\(section.replacingOccurrences(of: " & ", with: "-"))", of: settingsWindow)
        }
    }

    func test_snippetsPane_scrolledToThePlaceholderReference_isCaptured() {
        launch()
        send(.openSettings)
        XCTAssertTrue(settingsWindow.waitUntilExists(timeout: 10), "Settings window did not open")
        element(AccessibilityID.settingsSidebar("Snippets")).click()

        let reference = settingsWindow.descendants(matching: .any)
            .matching(NSPredicate(format: "label == 'Placeholders you can use in a snippet'")).firstMatch
        XCTAssertTrue(reference.waitUntilExists(timeout: 5), "no placeholder reference in the Snippets pane")
        let detailScroll = settingsWindow.scrollViews.element(boundBy: max(0, settingsWindow.scrollViews.count - 1))
        for _ in 0..<8 where !reference.isHittable {
            detailScroll.scroll(byDeltaX: 0, deltaY: -300)
        }
        XCTAssertTrue(reference.isHittable, "the placeholder reference is still below the fold")
        let finalToken = reference.staticTexts["{{cursor}}"]
        for _ in 0..<10 where !finalToken.isHittable || finalToken.frame.maxY > settingsWindow.frame.maxY - 32 {
            detailScroll.scroll(byDeltaX: 0, deltaY: -150)
        }
        XCTAssertTrue(finalToken.isHittable, "the capture includes the last placeholder")
        let standardDate = reference.staticTexts["{{date}}"]
        XCTAssertTrue(standardDate.exists)
        XCTAssertGreaterThan(standardDate.frame.height, 0)
        let tokens = [
            "{{date:dmy}}", "{{date:mdy}}", "{{time}}", "{{datetime}}", "{{isodate}}", "{{weekday}}",
            "{{date+1d}}", "{{clipboard}}", "{{selection}}", "{{uuid}}", "{{app}}", "{{cursor}}"
        ]
        for token in tokens {
            let keycap = reference.staticTexts[token]
            XCTAssertTrue(keycap.exists, "missing \(token)")
            XCTAssertGreaterThan(keycap.frame.height, 0, "\(token) is not rendered")
            XCTAssertLessThanOrEqual(keycap.frame.height, standardDate.frame.height + 2, "\(token) wrapped")
        }
        capture("settings-snippet-placeholders", of: settingsWindow)
    }

    func test_settingsAskedToOpenAtAPane_opensOnThatPane() {
        launch()
        send(.openSettingsAtData)
        XCTAssertTrue(settingsWindow.waitUntilExists(timeout: 10), "Settings window did not open")

        let data = element(AccessibilityID.settingsSidebar("Data"))
        XCTAssertTrue(data.waitUntilExists(timeout: 5))
        XCTAssertTrue(data.isSelected, "Settings opened on another pane than the one it was asked for")
    }

    func test_captureSettings_listsTheAppsThatAreAlwaysExcluded() {
        launch()
        send(.openSettings)
        XCTAssertTrue(settingsWindow.waitUntilExists(timeout: 10))
        element(AccessibilityID.settingsSidebar("Privacy")).click()

        XCTAssertTrue(
            element(AccessibilityID.allowExclusion("com.1password.1password")).waitUntilExists(timeout: 5),
            "1Password is excluded but not listed with its Allow control"
        )
        capture("settings-built-in-exclusions", of: settingsWindow)
    }

    /// Window order and activation are what these two tests measure, and macOS answers an activation request for a
    /// bundle ID with whichever copy of that app is already running, such as a Pesto installed with `make install`.
    private func skipWhileAnotherPestoRuns() throws {
        let others = NSRunningApplication.runningApplications(withBundleIdentifier: "net.copypesto.pesto")
        try XCTSkipUnless(others.isEmpty, "Quit the running Pesto first: its window state would answer for the test's")
    }

    func test_openingSettingsAgain_keepsOneWindowAndRaisesIt() throws {
        try skipWhileAnotherPestoRuns()
        launch()
        send(.openSettings)
        XCTAssertTrue(settingsWindow.waitUntilExists(timeout: 10))

        send(.openSettings)
        RunLoop.current.run(until: Date().addingTimeInterval(1))

        XCTAssertEqual(app.windows.matching(identifier: AccessibilityID.settingsWindow).count, 1)
        XCTAssertTrue(settingsWindow.isHittable, "the existing Settings window should be in front")
    }

    /// Opened from the shelf (a non-activating panel), another app is still the active one, and macOS refuses a
    /// cooperative activation: Settings used to appear behind that app.
    func test_settings_opensInFrontWhenAnotherAppIsActive() throws {
        try skipWhileAnotherPestoRuns()
        launch()
        let finder = XCUIApplication(bundleIdentifier: "com.apple.finder")
        finder.activate()
        RunLoop.current.run(until: Date().addingTimeInterval(1))
        XCTAssertEqual(finder.state, .runningForeground)

        send(.openSettings)

        XCTAssertTrue(settingsWindow.waitUntilExists(timeout: 10))
        let deadline = Date().addingTimeInterval(5)
        while app.state != .runningForeground,
              Date() < deadline
        {
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        XCTAssertEqual(
            app.state,
            .runningForeground,
            "Pesto did not become the active app, so Settings sits behind Finder"
        )
        XCTAssertTrue(settingsWindow.isHittable)
    }

    /// The switch is always usable. Under test the login-item backend refuses, which is what macOS does for a copy it
    /// will not register, so the person is told why and the switch stays off.
    func test_launchAtLogin_whenMacOSRefuses_staysOffAndSaysWhy() {
        launch()
        send(.openSettings)
        XCTAssertTrue(settingsWindow.waitUntilExists(timeout: 10))
        element(AccessibilityID.settingsSidebar("General")).click()

        let toggle = element(AccessibilityID.launchAtLoginToggle)
        XCTAssertTrue(toggle.isEnabled, "a switch that cannot be pressed never gets to ask macOS")
        toggle.click()

        XCTAssertTrue(
            element(AccessibilityID.launchAtLoginUnavailable).waitUntilExists(timeout: 5),
            "a refused switch gives no reason"
        )
        XCTAssertEqual("\(toggle.value ?? "")", "0")
    }

    func test_closingSettings_keepsTheAppRunning() {
        // Regression: closing Settings quit the whole app, taking the menu-bar item, hotkey and
        // pasteboard watcher with it.
        launch()
        send(.openSettings)
        XCTAssertTrue(settingsWindow.waitUntilExists(timeout: 10))

        settingsWindow.buttons[XCUIIdentifierCloseWindow].click()
        RunLoop.current.run(until: Date().addingTimeInterval(1.5))

        XCTAssertNotEqual(app.state, .notRunning, "closing Settings terminated the app")
        showOverlay()
    }

    func test_menuBarIcon_canBeHidden_andComesBack() throws {
        launch()
        send(.openSettings)
        XCTAssertTrue(settingsWindow.waitUntilExists(timeout: 10))
        element(AccessibilityID.settingsSidebar("General")).click()
        app.activate()
        let statusItem = app.statusItems.firstMatch
        guard statusItem.waitUntilExists(timeout: 10) else {
            // A full menu bar (Spotify, podcasts, ...) leaves Pesto's icon out; Settings then says so.
            let hint = element(AccessibilityID.settingsChoice("menuBarIcon", "crowdedHint"))
            XCTAssertTrue(
                hint.waitUntilExists(timeout: 10),
                "no icon in the menu bar and no word about it in Settings"
            )
            throw XCTSkip(
                "This Mac's menu bar has no room for Pesto's icon, so hiding and showing it cannot be checked."
            )
        }

        let toggle = element(AccessibilityID.settingsChoice("menuBarIcon", "toggle"))
        XCTAssertEqual("\(toggle.value ?? "")", "1")
        toggle.click()
        expectation(for: NSPredicate(format: "exists == false"), evaluatedWith: statusItem)
        waitForExpectations(timeout: 8)
        capture("settings-menu-bar-icon-hidden", of: settingsWindow)

        toggle.click()
        expectation(for: NSPredicate(format: "exists == true"), evaluatedWith: app.statusItems.firstMatch)
        waitForExpectations(timeout: 8)
    }

    func test_menuBarIcon_whenTheBarIsFull_settingsSaysWhereToGo() {
        launch(menuBarIsFull: true)
        send(.openSettings)
        XCTAssertTrue(settingsWindow.waitUntilExists(timeout: 10))
        element(AccessibilityID.settingsSidebar("General")).click()

        let hint = element(AccessibilityID.settingsChoice("menuBarIcon", "crowdedHint"))
        XCTAssertTrue(
            hint.waitUntilExists(timeout: 10),
            "a full menu bar leaves the icon out and Settings says nothing"
        )
        XCTAssertTrue("\(hint.value ?? hint.label)".contains("full"), "the hint does not name the cause")
        capture("settings-menu-bar-full", of: settingsWindow)
    }

    func test_dataImport_isOneMenuOfSources_notAButtonForOneApp() {
        launch()
        send(.openSettings)
        XCTAssertTrue(settingsWindow.waitUntilExists(timeout: 10))
        element(AccessibilityID.settingsSidebar("Data")).click()

        let menu = element(AccessibilityID.importFromAppMenu)
        XCTAssertTrue(menu.waitUntilExists(timeout: 10), "no import menu in Data")
        menu.click()

        XCTAssertTrue(element(AccessibilityID.importPasteButton).waitUntilExists(timeout: 5), "Paste is not offered")
        XCTAssertTrue(element(AccessibilityID.importMaccyButton).exists, "Maccy is not offered")
        XCTAssertTrue(element(AccessibilityID.importAlfredButton).exists, "Alfred is not offered")
        XCTAssertTrue(element(AccessibilityID.importSnippetsButton).exists, "a snippets file is not offered")
        capture("settings-data-import-menu", of: settingsWindow)
        app.typeKey(.escape, modifierFlags: [])
    }
}
