// SPDX-License-Identifier: MIT
import XCTest

final class OnboardingAndStatesTests: PestoUITestCase {
    private func openWelcome() {
        send(.showOnboarding)
        XCTAssertTrue(onboardingWindow.waitUntilExists(timeout: 10), "the welcome did not appear")
        XCTAssertTrue(element(AccessibilityID.onboardingWelcomePage).waitUntilExists(timeout: 10), "no first page")
    }

    /// The first page creates the key and moves on, with the permission (Continue) or without it (Not Now).
    private func moveToPracticePage(_ button: String = AccessibilityID.onboardingContinueButton) {
        let next = element(button)
        XCTAssertTrue(next.waitUntilExists(timeout: 10), "no \(button) on the first page")
        next.click()
        XCTAssertTrue(element(AccessibilityID.onboardingPracticePage).waitUntilExists(timeout: 10), "no second page")
    }

    private func waitForPracticeClip() -> Bool {
        let landed = XCTNSPredicateExpectation(
            predicate: NSPredicate(format: "value CONTAINS 'pine nuts'"),
            object: element(AccessibilityID.onboardingPracticeField)
        )
        return XCTWaiter.wait(for: [landed], timeout: 5) == .completed
    }

    private var practiceText: String {
        element(AccessibilityID.onboardingPracticeField).value as? String ?? ""
    }

    func test_onboarding_worksFromTheKeyboardAlone() {
        launch(accessibility: "denied")
        openWelcome()
        XCTAssertFalse(element(AccessibilityID.onboardingBackButton).exists, "the first page has nothing to go back to")

        app.typeKey("]", modifierFlags: .command)
        XCTAssertTrue(
            element(AccessibilityID.onboardingPracticePage).waitUntilExists(timeout: 10),
            "Command-] did not go on without the permission"
        )

        app.typeKey("[", modifierFlags: .command)
        XCTAssertTrue(
            element(AccessibilityID.onboardingWelcomePage).waitUntilExists(timeout: 5), "Command-[ did not go back"
        )

        app.typeKey(.escape, modifierFlags: [])
        waitForNonExistence(onboardingWindow, timeout: 5, "Escape did not close the welcome")
    }

    func test_firstRun_withAccessibilityDenied_asksInTheWelcomeAndNotInTheShelf() {
        launch(accessibility: "denied", defaults: [:])
        XCTAssertTrue(onboardingWindow.waitUntilExists(timeout: 10), "the welcome did not appear")
        app.activate()
        XCTAssertTrue(element(AccessibilityID.onboardingTurnOnButton).waitUntilExists(timeout: 5))
        capture("onboarding-welcome", of: onboardingWindow)
        moveToPracticePage(AccessibilityID.onboardingNotNowButton)
        capture("onboarding-practice-denied", of: onboardingWindow)

        showOverlay(expectingCards: false)
        XCTAssertFalse(
            element(AccessibilityID.accessibilityBanner).exists, "the welcome already asks: the shelf must not warn too"
        )
        overlay.typeKey(.escape, modifierFlags: [])
        waitForNonExistence(overlay, timeout: 5, "Esc should close the shelf")
        let done = element(AccessibilityID.onboardingDoneButton)
        XCTAssertTrue(done.waitUntilExists(timeout: 5), "Done button should be visible on welcome")
        done.click()
        waitForNonExistence(onboardingWindow, timeout: 5, "Done should close the welcome")

        showOverlay(expectingCards: false)
        XCTAssertTrue(
            element(AccessibilityID.accessibilityBanner).waitUntilExists(timeout: 5),
            "after the welcome the shelf says that auto-paste is off"
        )
        capture("overlay-accessibility-banner")
    }

    func test_companion_whenThePermissionArrives_thenItSaysSoAndTheWelcomeMovesOn() {
        launch(accessibility: "denied", defaults: [:])
        let turnOn = element(AccessibilityID.onboardingTurnOnButton)
        XCTAssertTrue(turnOn.waitUntilExists(timeout: 10))
        turnOn.click()
        let companion = element(AccessibilityID.permissionCompanion)
        // No System Settings opens in a UI test, so the panel appears after its four-second wait for the window.
        XCTAssertTrue(companion.waitUntilExists(timeout: 10), "the companion did not appear")
        XCTAssertTrue(element(AccessibilityID.permissionCompanionTile).exists)
        capture("companion-waiting", of: companion)

        send(.setAccessibilityTrusted)

        XCTAssertTrue(
            element(AccessibilityID.permissionCompanionBack).waitUntilExists(timeout: 5), "the companion did not notice"
        )
        XCTAssertTrue(
            element(AccessibilityID.onboardingPracticePage).waitUntilExists(timeout: 5),
            "the welcome did not move on by itself"
        )
        element(AccessibilityID.permissionCompanionBack).click()
        waitForNonExistence(companion, timeout: 5, "Back to Pesto did not close the companion")
    }

    func test_companion_whenClosed_thenItStaysClosed() {
        launch(accessibility: "denied", defaults: [:])
        let turnOn = element(AccessibilityID.onboardingTurnOnButton)
        XCTAssertTrue(turnOn.waitUntilExists(timeout: 10))
        turnOn.click()
        let companion = element(AccessibilityID.permissionCompanion)
        XCTAssertTrue(companion.waitUntilExists(timeout: 10))

        element(AccessibilityID.permissionCompanionClose).click()

        waitForNonExistence(companion, timeout: 5, "the companion did not close")
        XCTAssertTrue(element(AccessibilityID.onboardingTurnOnButton).exists, "the first page stays usable")
    }

    func test_practice_withThePermission_landsTheCopiedClipInTheField() {
        launch(seed: "empty", accessibility: "trusted")
        openWelcome()
        moveToPracticePage()
        element(AccessibilityID.onboardingCopySampleButton).click()

        showOverlay()
        app.typeKey(.return, modifierFlags: [])

        XCTAssertTrue(waitForPracticeClip(), "the clip did not land")
        XCTAssertTrue(onboardingWindow.exists, "the Return that picked the clip must not close the welcome")
        capture("onboarding-practice-landed", of: onboardingWindow)
    }

    func test_practice_withoutThePermission_theClipIsPastedByHand() {
        launch(seed: "empty", accessibility: "denied")
        openWelcome()
        moveToPracticePage(AccessibilityID.onboardingNotNowButton)
        element(AccessibilityID.onboardingCopySampleButton).click()

        showOverlay()
        app.typeKey(.return, modifierFlags: [])
        XCTAssertEqual(practiceText, "", "without the permission nothing lands by itself")

        app.typeKey("v", modifierFlags: .command)
        XCTAssertTrue(waitForPracticeClip(), "Command-V did not paste")
    }

    func test_onboarding_whenTheLoginSwitchIsRefused_keepsEveryLineInsideTheWindow() {
        launch(accessibility: "trusted")
        openWelcome()
        moveToPracticePage()

        let toggle = element(AccessibilityID.launchAtLoginToggle)
        XCTAssertTrue(toggle.waitUntilExists(timeout: 5))
        toggle.click()
        let caption = element(AccessibilityID.launchAtLoginUnavailable)
        XCTAssertTrue(
            caption.waitUntilExists(timeout: 5),
            "this copy cannot register a login item, so pressing the switch shows why"
        )
        let window = onboardingWindow.frame
        XCTAssertLessThanOrEqual(element(AccessibilityID.onboardingDoneButton).frame.maxY, window.maxY)
    }

    /// The welcome stays short; a person who wants to decide a little more opens the sheet.
    func test_onboarding_moreOptions_opensEveryChoice() {
        launch(accessibility: "trusted", updates: true)
        openWelcome()
        moveToPracticePage()
        XCTAssertFalse(element(AccessibilityID.onboardingDevicesToggle).exists, "the extra choices start out of sight")

        let more = element(AccessibilityID.onboardingMoreOptions)
        XCTAssertTrue(more.waitUntilExists(timeout: 5), "no More Options on the second page")
        more.click()

        for identifier in [
            AccessibilityID.onboardingDevicesToggle, AccessibilityID.onboardingLinkPreviewsToggle,
            AccessibilityID.onboardingRetentionPicker, AccessibilityID.onboardingUpdatesToggle
        ] {
            XCTAssertTrue(element(identifier).waitUntilExists(timeout: 5), "\(identifier) is not in the sheet")
        }
        capture("onboarding-more-options", of: onboardingWindow)
        let done = element(AccessibilityID.onboardingMoreOptionsDone)
        done.click()
        waitForNonExistence(done, timeout: 5, "Done did not close the sheet")
        XCTAssertTrue(onboardingWindow.exists)
    }

    func test_closingOnboarding_keepsTheAppRunning() {
        // Same over-release as the Settings window: the delegate owns the window and AppKit also released it.
        launch(accessibility: "denied", defaults: [:])
        XCTAssertTrue(onboardingWindow.waitUntilExists(timeout: 10))

        onboardingWindow.buttons[XCUIIdentifierCloseWindow].click()
        RunLoop.current.run(until: Date().addingTimeInterval(1.5))

        XCTAssertNotEqual(app.state, .notRunning, "closing onboarding terminated the app")
    }

    func test_onboardedUser_withAccessibilityGranted_seesNoOnboardingOrBanner() {
        launch()

        showOverlay()

        XCTAssertFalse(onboardingWindow.exists)
        XCTAssertFalse(element(AccessibilityID.accessibilityBanner).exists)
    }

    func test_emptyHistory_opensWithoutCards() {
        launch(seed: "empty")

        showOverlay(expectingCards: false)

        XCTAssertEqual(cards.count, 0)
        XCTAssertTrue(
            element(AccessibilityID.shelfEmptyState).waitUntilExists(timeout: 5),
            "empty shelf shows no explanation"
        )
        capture("overlay-empty")
    }

    func test_largeHistory_opensAndScrolls() {
        launch(seed: "large", timeout: 300)

        let start = Date()
        showOverlay()
        let opened = Date().timeIntervalSince(start)
        overlay.swipeLeft()
        overlay.swipeLeft()

        XCTAssertGreaterThan(cards.count, 0, "grid went blank after scrolling a 5,000-item history")
        XCTAssertLessThan(opened, 8, "overlay took \(opened) s to show with 5,000 items")
        capture("overlay-large-history")
    }

    func test_appearance_lightAndDark() {
        for mode in ["light", "dark"] {
            launch(defaults: ["hasOnboarded": "true", "appearanceMode": mode])
            showOverlay()
            XCTAssertTrue(overlay.exists, "overlay must be visible in \(mode) mode")
            XCTAssertGreaterThan(cards.count, 0, "seeded cards must render in \(mode) mode")
            capture("overlay-\(mode)")
            app.terminate()
            try? FileManager.default.removeItem(at: workDirectory.appendingPathComponent(UITestSupport.readyFileName))
        }
    }

    func test_onboarding_moreOptions_showsCustomRetentionSelection() {
        launch(accessibility: "trusted", defaults: ["retentionDays": "14"])
        XCTAssertTrue(onboardingWindow.waitUntilExists(timeout: 10))
        app.activate()
        moveToPracticePage()
        element(AccessibilityID.onboardingMoreOptions).click()

        let picker = element(AccessibilityID.onboardingRetentionPicker)
        XCTAssertTrue(picker.waitUntilExists(timeout: 5))
        XCTAssertEqual(picker.value as? String, "Custom (14 days)")
    }
}
