// SPDX-License-Identifier: MIT
import UIKit
import XCTest

/// Isolated full-coverage iOS/iPadOS smoothness and hitch benchmarks (`-UITestMode -UITestMotion`, `RealisticSeed`).
///
/// Seeds 1,200 realistic power-user clips ONCE into a throwaway session (`UITestSupport.readyMarker`), exceeding both
/// `PreviewTextCache` (1,024) and `CardSpecimen.textMemo` (512) capacities so cache-eviction decrypt/re-parse churn
/// is measured honestly. Personal history, Keychain sync keys, and iCloud Drive are never touched.
@MainActor
final class MobileScrollPerformanceTests: XCTestCase {
    private static let sharedSessionID = "mobile-perf-realistic-\(UUID().uuidString)"

    override func setUp() async throws {
        try await super.setUp()
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    override func tearDown() async throws {
        XCUIDevice.shared.orientation = .portrait
        try await super.tearDown()
    }

    private func makeBenchApp(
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
        return app
    }

    private func launchBenchApp(
        seed: String = "realistic",
        extraEnv: [String: String] = [:]
    )
    -> XCUIApplication {
        let app = makeBenchApp(seed: seed, extraEnv: extraEnv)
        app.launch()
        let ready = app.descendants(matching: .any)[MobileAccessibilityID.benchReady].firstMatch
        XCTAssertTrue(
            ready.waitForExistence(timeout: 120),
            "Expected 1,200-clip realistic seed to finish bootstrapping"
        )
        return app
    }

    private func mainGrid(in app: XCUIApplication) -> XCUIElement {
        app.scrollViews
            .matching(NSPredicate(format: "identifier != %@", MobileAccessibilityID.chipRow))
            .firstMatch
    }

    func test_01_whenScrollingRealisticGridFast_thenDecelerationHitchesAndMemoryAreMeasured() {
        let app = launchBenchApp()
        let grid = mainGrid(in: app)
        XCTAssertTrue(grid.waitForExistence(timeout: 10))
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
            grid.swipeUp(velocity: .fast)
            grid.swipeDown(velocity: .fast)
            grid.swipeDown(velocity: .fast)
            grid.swipeDown(velocity: .fast)
        }
    }

    func test_02_whenDraggingRealisticGridContinuously_thenDragSmoothnessAndCPUAreMeasured() {
        let app = launchBenchApp()
        let grid = mainGrid(in: app)
        XCTAssertTrue(grid.waitForExistence(timeout: 10))
        let low = grid.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.78))
        let high = grid.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.22))

        let options = XCTMeasureOptions()
        options.iterationCount = 5
        measure(
            metrics: [
                XCTOSSignpostMetric.scrollDraggingMetric,
                XCTCPUMetric(application: app),
                XCTMemoryMetric(application: app)
            ],
            options: options
        ) {
            low.press(forDuration: 0.05, thenDragTo: high)
            low.press(forDuration: 0.05, thenDragTo: high)
            high.press(forDuration: 0.05, thenDragTo: low)
            high.press(forDuration: 0.05, thenDragTo: low)
        }
    }

    func test_03_whenTappingToCopyBurst_thenCopyFlashAndGridInvalidationAreMeasured() {
        let app = launchBenchApp()
        let cards = app.descendants(matching: .any).matching(identifier: MobileAccessibilityID.clipCard)
        XCTAssertTrue(cards.firstMatch.waitForExistence(timeout: 10))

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
            let count = min(5, cards.count)
            for idx in 0..<count {
                cards.element(boundBy: idx).tap()
            }
        }
    }

    func test_04_whenSwitchingCollections_thenTransitionLatencyAndMemoryAreMeasured() {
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

    func test_05_whenSearchingAndScrollingResults_thenLiveFilterAndScrollAreMeasured() {
        let app = launchBenchApp()
        let grid = mainGrid(in: app)
        let searchField = app.searchFields.firstMatch
        guard grid.waitForExistence(timeout: 10), searchField.waitForExistence(timeout: 10) else {
            XCTFail("Expected grid and search field")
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
            grid.swipeUp(velocity: .fast)
            let clear = searchField.buttons["Clear text"].firstMatch
            if clear.waitForExistence(timeout: 2) { clear.tap() }
            searchField.typeText("basil")
            if clear.waitForExistence(timeout: 2) { clear.tap() }
            let cancel = app.buttons["Cancel"].firstMatch
            if cancel.exists { cancel.tap() }
        }
    }

    func test_06_whenTogglingMultiSelect_thenSelectionCycleIsMeasured() {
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
            let pickCount = min(5, cards.count)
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

    func test_07_whenOpeningAndClosingClipDetails_thenContextMenuAndSheetAreMeasured() {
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

    func test_08_whenWarmResumingFromBackground_thenForegroundActivationIsMeasured() {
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

    func test_09_whenColdLaunchingSeededApp_thenLaunchResponsivenessIsMeasured() {
        // Ensure the 1,200-clip session exists before measuring cold launch responsiveness.
        let primer = launchBenchApp()
        primer.terminate()

        let app = makeBenchApp()
        let options = XCTMeasureOptions()
        options.iterationCount = 3
        measure(metrics: [XCTApplicationLaunchMetric(waitUntilResponsive: true)], options: options) {
            app.launch()
        }
    }

    func test_10_whenRotatingOrientation_thenGridReflowIsMeasured() {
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

    func test_11_whenBenchmarkingKeyboardOpenAndSearch_thenNearCapStagesAreMeasured() {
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
}
