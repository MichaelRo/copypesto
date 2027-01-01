// SPDX-License-Identifier: MIT
import Synchronization
import UIKit
import XCTest

extension MobileScrollPerformanceTests {
    /// Blank-state cold launch baseline (empty store) to compare directly against `test_15` (1,200-clip preloaded).
    func test_00_whenColdLaunchingBlankEmptyApp_thenBaselineLaunchIsMeasured() {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMode", "-UITestMotion", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchEnvironment["PESTO_UITEST_SESSION"] = "mobile-perf-empty-\(UUID().uuidString)"
        app.launchEnvironment["PESTO_UITEST_SEED"] = "empty"
        app.launchEnvironment["PESTO_UITEST_DEFAULT_appearanceMode"] = "light"
        app.launchEnvironment["PESTO_UITEST_DEFAULT_linkPreviewsEnabled"] = "false"

        let options = XCTMeasureOptions()
        options.iterationCount = 3
        measure(metrics: [XCTApplicationLaunchMetric(waitUntilResponsive: true)], options: options) {
            app.launch()
        }
    }

    func test_09_whenOpeningAndClosingClipDetails_thenContextMenuAndSheetAreMeasured() {
        let app = launchBenchApp()
        let firstCard = app.descendants(matching: .any)[MobileAccessibilityID.clipCard].firstMatch
        XCTAssertTrue(firstCard.waitForExistence(timeout: 10))

        let options = XCTMeasureOptions()
        options.iterationCount = 3
        measure(
            metrics: [
                XCTClockMetric(),
                XCTCPUMetric(application: app),
                XCTMemoryMetric(application: app)
            ],
            options: options
        ) {
            openDetails(of: firstCard, in: app)
            dismissDetails(in: app)
        }
    }

    func test_10_whenEditingClipTextAndSaving_thenEditorAndReencryptAreMeasured() {
        let app = launchBenchApp()
        let searchField = app.searchFields.firstMatch
        XCTAssertTrue(searchField.waitForExistence(timeout: 10))
        searchField.tap()
        searchField.typeText("Release 5 Checklist")
        let card = app.descendants(matching: .any)[MobileAccessibilityID.clipCard].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 8), "Expected Release 5 Checklist text clip")

        let options = XCTMeasureOptions()
        options.iterationCount = 3
        measure(
            metrics: [
                XCTClockMetric(),
                XCTCPUMetric(application: app),
                XCTMemoryMetric(application: app)
            ],
            options: options
        ) {
            openDetails(of: card, in: app)
            let editor = app.textViews[MobileAccessibilityID.textEditor].firstMatch
            XCTAssertTrue(editor.waitForExistence(timeout: 3), "Expected in-place text editor")
            editor.tap()
            editor.typeText(" ok")
            dismissDetails(in: app)
            let undo = app.buttons[MobileAccessibilityID.undoButton].firstMatch
            _ = undo.waitForExistence(timeout: 3)
        }
    }

    func test_11_whenRunningOnDeviceAIAction_thenModelResponseAndSheetAreMeasured() throws {
        logDeviceContext("test_11_ai_summarize")
        let app = launchBenchApp()
        let searchField = app.searchFields.firstMatch
        XCTAssertTrue(searchField.waitForExistence(timeout: 10))
        searchField.tap()
        searchField.typeText("Release 5 Checklist")
        let card = app.descendants(matching: .any)[MobileAccessibilityID.clipCard].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 8))

        // Open Clip Details once to probe whether on-device Summarize is enabled on this device.
        openDetails(of: card, in: app)
        let probeAI = app.buttons["AI Actions"].firstMatch
        var canSummarize = false
        if probeAI.waitForExistence(timeout: 3) {
            probeAI.tap()
            let summarize = app.buttons["Summarize"].firstMatch
            canSummarize = summarize.waitForExistence(timeout: 3) && summarize.isEnabled
            if canSummarize {
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.1, dy: 0.1)).tap()
            }
        }
        dismissDetails(in: app)
        guard canSummarize else {
            throw XCTSkip("On-device Summarize AI action unavailable or disabled on this device")
        }

        let options = XCTMeasureOptions()
        options.iterationCount = 2
        measure(
            metrics: [
                XCTClockMetric(),
                XCTCPUMetric(application: app),
                XCTMemoryMetric(application: app)
            ],
            options: options
        ) {
            openDetails(of: card, in: app)
            let menu = app.buttons["AI Actions"].firstMatch
            XCTAssertTrue(menu.waitForExistence(timeout: 5), "Expected AI Actions menu in Clip Details")
            menu.tap()
            let action = app.buttons["Summarize"].firstMatch
            XCTAssertTrue(action.waitForExistence(timeout: 5), "Expected Summarize inside AI Actions")
            action.tap()
            let answer = app.descendants(matching: .any)[MobileAccessibilityID.aiAnswer].firstMatch
            XCTAssertTrue(answer.waitForExistence(timeout: 20), "Expected on-device AI Summarize answer")
            let done = app.buttons[MobileAccessibilityID.aiDone].firstMatch
            if done.waitForExistence(timeout: 2) { done.tap() }
            _ = answer.waitForNonExistence(timeout: 4)
            dismissDetails(in: app)
        }
    }

    func test_12_whenDeletingAndUndoingClip_thenSealedUndoRestoreIsMeasured() {
        let app = launchBenchApp()
        let firstCard = app.descendants(matching: .any)[MobileAccessibilityID.clipCard].firstMatch
        XCTAssertTrue(firstCard.waitForExistence(timeout: 10))

        let options = XCTMeasureOptions()
        options.iterationCount = 3
        measure(
            metrics: [
                XCTClockMetric(),
                XCTCPUMetric(application: app),
                XCTMemoryMetric(application: app)
            ],
            options: options
        ) {
            withoutIdleAnimationWait(in: app) {
                firstCard.press(forDuration: 0.9)
                let deleteBtn = app.buttons["Delete"].firstMatch
                XCTAssertTrue(deleteBtn.waitForExistence(timeout: 4), "Expected Delete in context menu")
                deleteBtn.tap()
            }
            let undo = app.buttons[MobileAccessibilityID.undoButton].firstMatch
            XCTAssertTrue(undo.waitForExistence(timeout: 5), "Expected Undo banner after Delete")
            undo.tap()
            XCTAssertTrue(undo.waitForNonExistence(timeout: 5), "Expected Undo restore to dismiss banner")
        }
    }

    func test_13_whenFillingSnippetSheet_thenPlaceholderExpansionIsMeasured() {
        let app = launchBenchApp(extraEnv: MobileUITestCase.copiesOnTap)
        let searchField = app.searchFields.firstMatch
        XCTAssertTrue(searchField.waitForExistence(timeout: 10))
        searchField.tap()
        searchField.typeText("Dinner Invite #7")
        let card = app.descendants(matching: .any)[MobileAccessibilityID.clipCard].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 8), "Expected Dinner Invite #7 snippet clip")

        let options = XCTMeasureOptions()
        options.iterationCount = 3
        measure(
            metrics: [
                XCTClockMetric(),
                XCTCPUMetric(application: app),
                XCTMemoryMetric(application: app)
            ],
            options: options
        ) {
            card.tap()
            let sheet = app.descendants(matching: .any)[MobileAccessibilityID.snippetFillSheet].firstMatch
            XCTAssertTrue(sheet.waitForExistence(timeout: 5), "Expected snippet fill-in sheet")
            let copyBtn = app.buttons[MobileAccessibilityID.snippetCopyButton].firstMatch
            if copyBtn.waitForExistence(timeout: 2), copyBtn.isEnabled {
                copyBtn.tap()
            } else {
                app.swipeDown()
            }
            _ = sheet.waitForNonExistence(timeout: 5)
        }
    }

    func test_14_whenWarmResumingFromBackground_thenForegroundActivationIsMeasured() {
        let app = launchBenchApp()
        let grid = mainGrid(in: app)
        XCTAssertTrue(grid.waitForExistence(timeout: 10))

        let options = XCTMeasureOptions()
        options.iterationCount = 3
        measure(
            metrics: [
                XCTClockMetric(),
                XCTCPUMetric(application: app),
                XCTMemoryMetric(application: app)
            ],
            options: options
        ) {
            XCUIDevice.shared.press(.home)
            app.activate()
            XCTAssertTrue(grid.waitForExistence(timeout: 10))
        }
    }

    func test_15_whenColdLaunchingSeededApp_thenLaunchResponsivenessIsMeasured() {
        let primer = launchBenchApp()
        primer.terminate()

        let app = makeBenchApp()
        let options = XCTMeasureOptions()
        options.iterationCount = 3
        measure(metrics: [XCTApplicationLaunchMetric(waitUntilResponsive: true)], options: options) {
            app.launch()
        }
    }

    func test_16_whenRotatingOrientation_thenGridReflowIsMeasured() {
        let app = launchBenchApp()
        let grid = mainGrid(in: app)
        XCTAssertTrue(grid.waitForExistence(timeout: 10))

        let options = XCTMeasureOptions()
        options.iterationCount = 3
        measure(
            metrics: [
                XCTClockMetric(),
                XCTCPUMetric(application: app),
                XCTMemoryMetric(application: app)
            ],
            options: options
        ) {
            XCUIDevice.shared.orientation = .landscapeLeft
            XCTAssertTrue(grid.waitForExistence(timeout: 5))
            XCUIDevice.shared.orientation = .portrait
            XCTAssertTrue(grid.waitForExistence(timeout: 5))
        }
    }

    func test_17_whenBenchmarkingKeyboardOpenAndSearch_thenNearCapStagesAreMeasured() {
        let app = launchBenchApp(extraEnv: ["PESTO_UITEST_BENCH_KEYBOARD": "1"])
        let summaryEl = app.descendants(matching: .any)[MobileAccessibilityID.keyboardBenchSummary].firstMatch
        XCTAssertTrue(summaryEl.waitForExistence(timeout: 60), "Expected keyboard stage benchmark report")
        let report = summaryEl.label
        XCTAssertTrue(report.contains("KEYBOARD_BENCH file="), "Unexpected keyboard report: \(report)")
        XCTAssertFalse(report.contains("ERROR"), "Keyboard benchmark failed: \(report)")
        NSLog("%@", report)
        let attachment = XCTAttachment(string: report)
        attachment.name = "KeyboardStageBench"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    /// Deep marathon scroll: 24 consecutive downward 6,500 pt/s flicks without waiting for settle (using screen-space
    /// `app.coordinate` so zero accessibility IPC slows the flicks), then 24 rapid flicks back up.
    func test_18_whenDeepScrollingCrazyFastAcrossHundredsOfCards_thenMemoryCPUAndHitchesAreMeasured() {
        ensureSeedPrimed()
        waitForNominalThermalState()
        logDeviceContext("test_18_deep_marathon_light")
        let app = launchBenchApp()
        let grid = mainGrid(in: app)
        XCTAssertTrue(grid.waitForExistence(timeout: 10))
        let points = screenDragPoints(for: grid, in: app, lowFraction: 0.86, highFraction: 0.14)
        let marathonFlick = XCUIGestureVelocity(6500)

        let options = XCTMeasureOptions()
        options.iterationCount = 3
        measure(
            metrics: [
                XCTOSSignpostMetric.scrollDecelerationMetric,
                XCTOSSignpostMetric.scrollDraggingMetric,
                XCTCPUMetric(application: app),
                XCTMemoryMetric(application: app)
            ],
            options: options
        ) {
            withoutIdleAnimationWait(in: app) {
                for _ in 0..<24 {
                    points.bottom.press(
                        forDuration: 0.005, thenDragTo: points.top,
                        withVelocity: marathonFlick, thenHoldForDuration: 0.0
                    )
                }
                for _ in 0..<24 {
                    points.top.press(
                        forDuration: 0.005, thenDragTo: points.bottom,
                        withVelocity: marathonFlick, thenHoldForDuration: 0.0
                    )
                }
            }
        }
    }

    /// Dark Mode interrupted scroll parity: exercises translucent Dark Mode card fills + shadows + glass chrome on 120
    /// Hz.
    func test_19_whenScrollingDarkModeRealisticGrid_thenDarkShadowAndGlassHitchesAreMeasured() {
        ensureSeedPrimed()
        waitForNominalThermalState()
        logDeviceContext("test_19_dark_mode_interrupted")
        let app = launchBenchApp(extraEnv: ["PESTO_UITEST_DEFAULT_appearanceMode": "dark"])
        let grid = mainGrid(in: app)
        XCTAssertTrue(grid.waitForExistence(timeout: 10))
        let points = screenDragPoints(for: grid, in: app, lowFraction: 0.85, highFraction: 0.15)
        let fastFlick = XCUIGestureVelocity(5500)

        let options = XCTMeasureOptions()
        options.iterationCount = 5
        measure(
            metrics: [
                XCTOSSignpostMetric.scrollDecelerationMetric,
                XCTOSSignpostMetric.scrollDraggingMetric,
                XCTCPUMetric(application: app),
                XCTMemoryMetric(application: app)
            ],
            options: options
        ) {
            withoutIdleAnimationWait(in: app) {
                for _ in 0..<8 {
                    points.bottom.press(
                        forDuration: 0.005, thenDragTo: points.top,
                        withVelocity: fastFlick, thenHoldForDuration: 0.0
                    )
                }
                for _ in 0..<8 {
                    points.top.press(
                        forDuration: 0.005, thenDragTo: points.bottom,
                        withVelocity: fastFlick, thenHoldForDuration: 0.0
                    )
                }
            }
        }
    }

    /// Heavy JSON card long-press context menu: exercises synchronous `StructuredPaste` + `EntityDetector` +
    /// `AIAvailability`.
    func test_20_whenLongPressingHeavyJSONCard_thenIOSContextMenuLatencyIsMeasured() {
        logDeviceContext("test_20_heavy_json_context_menu")
        let app = launchBenchApp()
        let searchField = app.searchFields.firstMatch
        XCTAssertTrue(searchField.waitForExistence(timeout: 10))
        searchField.tap()
        searchField.typeText("hitchMs")
        let card = app.descendants(matching: .any)[MobileAccessibilityID.clipCard].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 8), "Expected heavy JSON clip card")
        let safeDismiss = app.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.08))

        let options = XCTMeasureOptions()
        options.iterationCount = 3
        measure(
            metrics: [
                XCTClockMetric(),
                XCTCPUMetric(application: app),
                XCTMemoryMetric(application: app)
            ],
            options: options
        ) {
            withoutIdleAnimationWait(in: app) {
                card.press(forDuration: 0.9)
                let edit = app.buttons["Edit"].firstMatch
                let details = app.buttons["Details"].firstMatch
                let item = edit.waitForExistence(timeout: 5) ? edit : details
                XCTAssertTrue(item.exists, "Expected context menu on heavy JSON card")
                safeDismiss.tap()
                _ = item.waitForNonExistence(timeout: 3)
            }
        }
    }

    func switchToPestoKeyboard(in app: XCUIApplication) -> Bool {
        if app.buttons["Search Clips"].waitForExistence(timeout: 1.5) {
            return true
        }
        let globePred = NSPredicate(format: "label ==[c] 'next keyboard'")
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let appGlobe = app.buttons.matching(globePred).firstMatch
        let sbGlobe = springboard.buttons.matching(globePred).firstMatch
        let globe: XCUIElement? = if appGlobe.waitForExistence(timeout: 3) {
            appGlobe
        } else if sbGlobe.waitForExistence(timeout: 3) {
            sbGlobe
        } else {
            nil
        }
        guard let globe else { return false }
        globe.press(forDuration: 0.9)
        let pestoChoicePred = NSPredicate(format: "label BEGINSWITH[c] 'Pesto'")
        let hostChoice = app.descendants(matching: .any).matching(pestoChoicePred).firstMatch
        let sbChoice = springboard.descendants(matching: .any).matching(pestoChoicePred).firstMatch
        if hostChoice.waitForExistence(timeout: 3) {
            hostChoice.tap()
            return true
        }
        if sbChoice.waitForExistence(timeout: 3) {
            sbChoice.tap()
            return true
        }
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.2)).tap()
        return false
    }

    /// Switches back off Pesto Keyboard (by tapping the Globe key once) so subsequent tests and normal typing
    /// return to the system keyboard instead of staying pinned on Pesto Keyboard.
    func restoreSystemKeyboard(in app: XCUIApplication) {
        let searchClips = app.buttons["Search Clips"].firstMatch
        guard searchClips.waitForExistence(timeout: 1.5) else { return }
        let globePred = NSPredicate(format: "label ==[c] 'next keyboard'")
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let appGlobe = app.buttons.matching(globePred).firstMatch
        let sbGlobe = springboard.buttons.matching(globePred).firstMatch
        if appGlobe.waitForExistence(timeout: 1.0) {
            appGlobe.tap()
            _ = searchClips.waitForNonExistence(timeout: 1.5)
        } else if sbGlobe.waitForExistence(timeout: 1.0) {
            sbGlobe.tap()
            _ = searchClips.waitForNonExistence(timeout: 1.5)
        }
    }

    func registerLiveKeyboardTeardown(
        for app: XCUIApplication,
        isCleanedUp: @escaping @Sendable () -> Bool
    ) {
        addTeardownBlock { [weak self] in
            guard let self else { return }
            self.restoreSystemKeyboard(in: app)
            guard !isCleanedUp() else { return }
            app.terminate()
            let cleaner = self.launchBenchApp(extraEnv: ["PESTO_UITEST_KEYBOARD_SANDBOX_READ": "1"])
            _ = cleaner.descendants(matching: .any)[MobileAccessibilityID.keyboardBenchSummary]
                .firstMatch.waitForExistence(timeout: 20)
            cleaner.terminate()
        }
    }

    /// Live `PestoKeyboard.appex` benchmark inside Pesto's isolated `-UITestMode` text editor using the auto-expiring
    /// sibling `bench-quick-insert/` sandbox + separate Keychain account (zero personal data read or modified).
    func test_21_whenOpeningLivePestoKeyboardInTextEditor_thenRealExtensionLaunchIsMeasured() throws {
        logDeviceContext("test_21_live_keyboard")
        let app = launchBenchApp(extraEnv: ["PESTO_UITEST_KEYBOARD_SANDBOX": "1"])
        let cleanedUp = Mutex(false)
        registerLiveKeyboardTeardown(for: app) { cleanedUp.withLock { $0 } }
        let readyEl = app.descendants(matching: .any)[MobileAccessibilityID.keyboardBenchSummary].firstMatch
        XCTAssertTrue(readyEl.waitForExistence(timeout: 60), "Expected live keyboard sandbox to initialize")
        let setupReport = readyEl.label
        XCTAssertTrue(setupReport.contains("LIVE_KB_SANDBOX_READY"), "Sandbox setup failed: \(setupReport)")
        NSLog("%@", setupReport)

        // Pick the pinned "Release 5 Checklist" text card directly on screen (never focusing searchField), so
        // dismissing Edit genuinely dismisses PestoKeyboard down between every cycle.
        let card = app.descendants(matching: .any).matching(
            NSPredicate(
                format: "identifier == %@ AND label CONTAINS[c] %@",
                MobileAccessibilityID.clipCard, "Release 5 Checklist"
            )
        ).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 8), "Expected pinned Release 5 Checklist card on screen")

        var switchedToPesto = false
        for cycle in 0..<10 {
            openDetails(of: card, in: app)
            let editor = app.textViews[MobileAccessibilityID.textEditor].firstMatch
            XCTAssertTrue(editor.waitForExistence(timeout: 5))
            if cycle == 0 {
                switchedToPesto = switchToPestoKeyboard(in: app)
                try XCTSkipUnless(switchedToPesto, "Pesto Keyboard is not enabled on this device")
            } else {
                _ = app.buttons["Search Clips"].firstMatch.waitForExistence(timeout: 3)
            }
            RunLoop.current.run(until: Date().addingTimeInterval(1.2))
            if cycle == 0 {
                let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
                shot.name = "LiveKB_Visible_Open1"
                shot.lifetime = .keepAlways
                add(shot)
            }
            if cycle == 9 {
                restoreSystemKeyboard(in: app)
            }
            dismissDetails(in: app)
            _ = app.buttons["Search Clips"].firstMatch.waitForNonExistence(timeout: 3)
            RunLoop.current.run(until: Date().addingTimeInterval(0.6))
        }

        app.terminate()
        let readerApp = launchBenchApp(extraEnv: ["PESTO_UITEST_KEYBOARD_SANDBOX_READ": "1"])
        cleanedUp.withLock { $0 = true }
        let metricsEl = readerApp.descendants(matching: .any)[MobileAccessibilityID.keyboardBenchSummary].firstMatch
        XCTAssertTrue(metricsEl.waitForExistence(timeout: 30), "Expected live keyboard metrics readout")
        let metricsReport = metricsEl.label
        NSLog("LIVE_KB_REPORT (switched=%d): %@", switchedToPesto ? 1 : 0, metricsReport)
        let attachment = XCTAttachment(string: "\(setupReport)\n\(metricsReport)")
        attachment.name = "LiveKeyboardAppexBench"
        attachment.lifetime = .keepAlways
        add(attachment)
        XCTAssertFalse(
            metricsReport.contains("LIVE_KB_APPEX_EMPTY") || metricsReport.contains("ERROR"),
            "Live keyboard recorded no valid opens: \(metricsReport)"
        )
    }
}
