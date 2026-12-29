// SPDX-License-Identifier: MIT
import UIKit
import XCTest

/// Isolated iOS/iPadOS smoothness and hitch benchmarks (`-UITestMode -UITestMotion`).
///
/// Runs against a throwaway session directory, isolated `UserDefaults`, in-memory secrets, and zero iCloud Drive
/// access, so personal history and sync folders are never touched. Run on a physical device in `Profile` (`-O`) via
/// `make bench-ios-device` to measure real 120 Hz ProMotion hitches, CPU, and memory.
@MainActor
final class MobileScrollPerformanceTests: XCTestCase {
    override func setUp() async throws {
        try await super.setUp()
        continueAfterFailure = false
    }

    private func launchBenchApp(seed: String = "large", extraClips: Int = 120) -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMode", "-UITestMotion", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchEnvironment["PESTO_UITEST_SESSION"] = "mobile-perf-\(UUID().uuidString)"
        app.launchEnvironment["PESTO_UITEST_SEED"] = seed
        app.launchEnvironment["PESTO_UITEST_DEFAULT_appearanceMode"] = "light"
        if extraClips > 0 {
            app.launchEnvironment["PESTO_UITEST_EXTRA_CLIPS"] = "\(extraClips)"
        }
        app.launch()
        return app
    }

    private func mainGrid(in app: XCUIApplication) -> XCUIElement {
        app.scrollViews
            .matching(NSPredicate(format: "identifier != %@", MobileAccessibilityID.chipRow))
            .firstMatch
    }

    func test_whenScrollingLargeGrid_thenScrollDecelerationAndMemoryAreMeasured() {
        let app = launchBenchApp(seed: "large")
        let grid = mainGrid(in: app)
        XCTAssertTrue(grid.waitForExistence(timeout: 20))

        let options = XCTMeasureOptions()
        options.iterationCount = 3
        measure(
            metrics: [
                XCTOSSignpostMetric.scrollDecelerationMetric,
                XCTCPUMetric(application: app),
                XCTMemoryMetric(application: app)
            ],
            options: options
        ) {
            grid.swipeUp(velocity: .fast)
            grid.swipeDown(velocity: .fast)
        }
    }

    func test_whenSwitchingCollections_thenTransitionLatencyAndMemoryAreMeasured() {
        let app = launchBenchApp(seed: "large")
        let grid = mainGrid(in: app)
        XCTAssertTrue(grid.waitForExistence(timeout: 20))

        let pinned = app.buttons["Pinned"].firstMatch
        let all = app.buttons["All"].firstMatch
        guard pinned.waitForExistence(timeout: 10), all.waitForExistence(timeout: 10) else {
            XCTFail("Expected All and Pinned collection chips")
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
            all.tap()
        }
    }

    func test_whenSearchingAndTogglingMultiSelect_thenInteractionLatencyIsMeasured() {
        let app = launchBenchApp(seed: "large")
        let grid = mainGrid(in: app)
        XCTAssertTrue(grid.waitForExistence(timeout: 20))

        let selectButton = app.buttons[MobileAccessibilityID.selectClipsButton].firstMatch
        let searchField = app.searchFields.firstMatch
        XCTAssertTrue(selectButton.waitForExistence(timeout: 10))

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
            if searchField.waitForExistence(timeout: 3) {
                searchField.tap()
                searchField.typeText("pesto")
                let clear = searchField.buttons["Clear text"].firstMatch
                if clear.exists { clear.tap() }
            }
            let done = app.buttons["Done"].firstMatch
            if done.exists { done.tap() } else if selectButton.exists { selectButton.tap() }
        }
    }

    func test_whenOpeningAndClosingClipDetails_thenSheetTransitionIsMeasured() {
        let app = launchBenchApp(seed: "large")
        let firstCard = app.descendants(matching: .any)[MobileAccessibilityID.clipCard].firstMatch
        XCTAssertTrue(firstCard.waitForExistence(timeout: 20))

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
            firstCard.tap()
            let detail = app.descendants(matching: .any)[MobileAccessibilityID.clipDetail].firstMatch
            _ = detail.waitForExistence(timeout: 5)
            let done = app.buttons["Done"].firstMatch
            if done.exists {
                done.tap()
            } else {
                app.swipeDown()
            }
            _ = firstCard.waitForExistence(timeout: 5)
        }
    }
}
