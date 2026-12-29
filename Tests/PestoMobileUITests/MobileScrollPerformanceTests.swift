// SPDX-License-Identifier: MIT
import UIKit
import XCTest

/// Isolated iOS/iPadOS smoothness and hitch benchmarks (`-UITestMode -UITestMotion`, `SeedProfile.realistic`).
///
/// Runs against a throwaway session directory, isolated `UserDefaults`, in-memory secrets, disabled link preview
/// network fetches, and zero iCloud Drive access, so personal history and sync folders are never touched.
/// All tests share one seeded `realistic` session (`UITestSupport.readyMarker`) so heavy seeding runs once per run.
@MainActor
final class MobileScrollPerformanceTests: XCTestCase {
    private static let sharedSessionID = "mobile-perf-realistic-\(UUID().uuidString)"

    override func setUp() async throws {
        try await super.setUp()
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    private func launchBenchApp(
        seed: String = "realistic",
        extraEnv: [String: String] = [:]
    )
    -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMode", "-UITestMotion", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchEnvironment["PESTO_UITEST_SESSION"] = Self.sharedSessionID
        app.launchEnvironment["PESTO_UITEST_SEED"] = seed
        app.launchEnvironment["PESTO_UITEST_DEFAULT_appearanceMode"] = "light"
        app.launchEnvironment["PESTO_UITEST_DEFAULT_linkPreviewsEnabled"] = "false"
        for (key, value) in extraEnv {
            app.launchEnvironment[key] = value
        }
        app.launch()
        let ready = app.descendants(matching: .any)[MobileAccessibilityID.benchReady].firstMatch
        XCTAssertTrue(ready.waitForExistence(timeout: 60), "Expected realistic seed to finish bootstrapping")
        return app
    }

    private func mainGrid(in app: XCUIApplication) -> XCUIElement {
        app.scrollViews
            .matching(NSPredicate(format: "identifier != %@", MobileAccessibilityID.chipRow))
            .firstMatch
    }

    func test_whenScrollingRealisticGrid_thenScrollDecelerationAndMemoryAreMeasured() {
        let app = launchBenchApp()
        let grid = mainGrid(in: app)
        XCTAssertTrue(grid.waitForExistence(timeout: 10))
        // One warm-up swipe so initial lazy layout and store warm-up don't skew iteration 1.
        grid.swipeUp(velocity: .fast)
        grid.swipeDown(velocity: .fast)

        let options = XCTMeasureOptions()
        options.iterationCount = 5
        measure(
            metrics: [
                XCTOSSignpostMetric.scrollDecelerationMetric,
                XCTCPUMetric(application: app),
                XCTMemoryMetric(application: app)
            ],
            options: options
        ) {
            grid.swipeUp(velocity: .fast)
            grid.swipeUp(velocity: .fast)
            grid.swipeDown(velocity: .fast)
            grid.swipeDown(velocity: .fast)
        }
    }

    func test_whenSwitchingCollections_thenTransitionLatencyAndMemoryAreMeasured() {
        let app = launchBenchApp()
        let all = app.buttons["All"].firstMatch
        let pinned = app.buttons["Pinned"].firstMatch
        let trip = app.buttons["Trip"].firstMatch
        guard all.waitForExistence(timeout: 10),
              pinned.waitForExistence(timeout: 10),
              trip.waitForExistence(timeout: 10) else
        {
            XCTFail("Expected All, Pinned, and Trip collection chips")
            return
        }

        let options = XCTMeasureOptions()
        options.iterationCount = 5
        measure(
            metrics: [
                XCTClockMetric(),
                XCTCPUMetric(application: app),
                XCTMemoryMetric(application: app)
            ],
            options: options
        ) {
            pinned.tap()
            trip.tap()
            all.tap()
        }
    }

    func test_whenSearchingRealisticHistory_thenTypingAndClearingAreMeasured() {
        let app = launchBenchApp()
        let searchField = app.searchFields.firstMatch
        guard searchField.waitForExistence(timeout: 10) else {
            XCTFail("Expected search field in realistic library")
            return
        }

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
            searchField.tap()
            searchField.typeText("pesto")
            let clear = searchField.buttons["Clear text"].firstMatch
            if clear.waitForExistence(timeout: 2) { clear.tap() }
            let cancel = app.buttons["Cancel"].firstMatch
            if cancel.exists { cancel.tap() }
        }
    }

    func test_whenTogglingMultiSelect_thenSelectionCycleIsMeasured() {
        let app = launchBenchApp()
        let selectButton = app.buttons[MobileAccessibilityID.selectClipsButton].firstMatch
        guard selectButton.waitForExistence(timeout: 10) else {
            XCTFail("Expected select-clips button")
            return
        }
        let cards = app.descendants(matching: .any).matching(identifier: MobileAccessibilityID.clipCard)
        XCTAssertTrue(cards.firstMatch.waitForExistence(timeout: 10))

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
            selectButton.tap()
            let pickCount = min(3, cards.count)
            for idx in 0..<pickCount {
                cards.element(boundBy: idx).tap()
            }
            let done = app.buttons["Done"].firstMatch
            if done.waitForExistence(timeout: 3) {
                done.tap()
            } else if selectButton.exists {
                selectButton.tap()
            }
        }
    }

    func test_whenOpeningAndClosingClipDetails_thenSheetTransitionIsMeasured() {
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
            // Tapping a card copies on iOS; opening Clip Details goes through the card's context menu.
            firstCard.press(forDuration: 0.7)
            let detailsItem = app.buttons["Details"].firstMatch
            XCTAssertTrue(detailsItem.waitForExistence(timeout: 5), "Expected Details in card context menu")
            detailsItem.tap()
            let detail = app.descendants(matching: .any)[MobileAccessibilityID.clipDetail].firstMatch
            XCTAssertTrue(detail.waitForExistence(timeout: 5), "Expected Clip Details sheet to open")
            let done = app.buttons["Done"].firstMatch
            if done.waitForExistence(timeout: 2) {
                done.tap()
            } else {
                app.swipeDown()
            }
            XCTAssertTrue(firstCard.waitForExistence(timeout: 5))
        }
    }

    func test_whenBenchmarkingKeyboardOpenAndSearch_thenStagesAreMeasured() {
        let app = launchBenchApp(extraEnv: ["PESTO_UITEST_BENCH_KEYBOARD": "1"])
        let summaryEl = app.descendants(matching: .any)[MobileAccessibilityID.keyboardBenchSummary].firstMatch
        XCTAssertTrue(summaryEl.waitForExistence(timeout: 45), "Expected keyboard stage benchmark report")
        let report = summaryEl.label
        XCTAssertTrue(report.contains("KEYBOARD_BENCH file="), "Unexpected keyboard report: \(report)")
        XCTAssertFalse(report.contains("ERROR"), "Keyboard benchmark failed: \(report)")
        NSLog("%@", report)
        let attachment = XCTAttachment(string: report)
        attachment.name = "KeyboardStageBench"
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
