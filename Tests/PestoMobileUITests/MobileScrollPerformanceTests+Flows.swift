// SPDX-License-Identifier: MIT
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
        let app = launchBenchApp()
        let searchField = app.searchFields.firstMatch
        XCTAssertTrue(searchField.waitForExistence(timeout: 10))
        searchField.tap()
        searchField.typeText("Release 5 Checklist")
        let card = app.descendants(matching: .any)[MobileAccessibilityID.clipCard].firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 8))

        let safeCorner = app.coordinate(withNormalizedOffset: CGVector(dx: 0.05, dy: 0.05))
        var canSummarize = false
        withoutIdleAnimationWait(in: app) {
            card.press(forDuration: 0.9)
            let aiMenu = app.buttons["AI Actions"].firstMatch
            if aiMenu.waitForExistence(timeout: 3) {
                aiMenu.tap()
                let summarize = app.buttons["Summarize"].firstMatch
                canSummarize = summarize.waitForExistence(timeout: 3) && summarize.isEnabled
            }
            safeCorner.tap()
            _ = aiMenu.waitForNonExistence(timeout: 3)
            RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        }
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
            withoutIdleAnimationWait(in: app) {
                card.press(forDuration: 1.0)
                let menu = app.buttons["AI Actions"].firstMatch
                XCTAssertTrue(menu.waitForExistence(timeout: 5), "Expected AI Actions menu")
                menu.tap()
                let action = app.buttons["Summarize"].firstMatch
                XCTAssertTrue(action.waitForExistence(timeout: 5), "Expected Summarize inside AI Actions")
                action.tap()
            }
            let answer = app.descendants(matching: .any)[MobileAccessibilityID.aiAnswer].firstMatch
            XCTAssertTrue(answer.waitForExistence(timeout: 20), "Expected on-device AI Summarize answer")
            let done = app.buttons[MobileAccessibilityID.aiDone].firstMatch
            if done.waitForExistence(timeout: 2) { done.tap() }
            _ = answer.waitForNonExistence(timeout: 4)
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
        let app = launchBenchApp()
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

    /// Deep marathon scroll: 24 consecutive downward 5,000 pt/s flicks without waiting for settle (loading hundreds
    /// of mixed photo/GIF/code/file/OCR cards well past every in-memory cache cap), then 24 rapid flicks back up.
    func test_18_whenDeepScrollingCrazyFastAcrossHundredsOfCards_thenMemoryCPUAndHitchesAreMeasured() {
        let app = launchBenchApp()
        let grid = mainGrid(in: app)
        XCTAssertTrue(grid.waitForExistence(timeout: 10))
        let bottom = grid.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.86))
        let top = grid.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.14))
        let marathonFlick = XCUIGestureVelocity(5000)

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
                    bottom.press(
                        forDuration: 0.01, thenDragTo: top,
                        withVelocity: marathonFlick, thenHoldForDuration: 0.0
                    )
                }
                for _ in 0..<24 {
                    top.press(
                        forDuration: 0.01, thenDragTo: bottom,
                        withVelocity: marathonFlick, thenHoldForDuration: 0.0
                    )
                }
            }
        }
    }
}
