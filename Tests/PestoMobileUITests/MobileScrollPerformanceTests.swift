// SPDX-License-Identifier: MIT
import UIKit
import XCTest

/// Full-coverage isolated iOS/iPadOS smoothness and latency benchmarks (`-UITestMode -UITestMotion`, `RealisticSeed`).
///
/// Seeds 1,200 realistic power-user clips ONCE into a throwaway session (`UITestSupport.readyMarker`), exceeding both
/// `PreviewTextCache` (1,024) and `CardSpecimen.textMemo` (512) capacities so cache-eviction decrypt/re-parse churn
/// is measured honestly. Personal history, Keychain sync keys, and iCloud Drive are never touched.
@MainActor
final class MobileScrollPerformanceTests: XCTestCase {
    private static let sharedSessionID = "mobile-perf-realistic-\(UUID().uuidString)"
    private static var seedPrimed = false

    /// Primes the 1,200-clip realistic store once in a throwaway setup launch so the first measured scroll test never
    /// pays the `+19 MB` `RealisticSeedArt` static-cache handicap (Wave 6).
    func ensureSeedPrimed() {
        guard !Self.seedPrimed else { return }
        let primer = launchBenchApp()
        primer.terminate()
        Self.seedPrimed = true
    }

    /// Waits briefly for thermal state to return to `.nominal` before scroll benchmarks so throttling from an earlier
    /// test cannot skew Light vs Dark comparisons (Wave 6).
    func waitForNominalThermalState(timeout: TimeInterval = 45) {
        let deadline = Date().addingTimeInterval(timeout)
        while ProcessInfo.processInfo.thermalState != .nominal, Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(1.0))
        }
    }

    override func setUp() async throws {
        try await super.setUp()
        continueAfterFailure = false
        XCUIDevice.shared.orientation = .portrait
    }

    override func tearDown() async throws {
        XCUIDevice.shared.orientation = .portrait
        try await super.tearDown()
    }

    func makeBenchApp(
        seed: String = "realistic",
        extraEnv: [String: String] = [:]
    )
    -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments = ["-UITestMode", "-UITestMotion", "-AppleLanguages", "(en)", "-AppleLocale", "en_US"]
        app.launchEnvironment["PESTO_UITEST_SESSION"] = Self.sharedSessionID
        app.launchEnvironment["PESTO_UITEST_SEED"] = seed
        if seed == "realistic" {
            app.launchEnvironment["PESTO_UITEST_REALISTIC_COUNT"] =
                ProcessInfo.processInfo.environment["PESTO_UITEST_REALISTIC_COUNT"] ?? "5000"
        }
        app.launchEnvironment["PESTO_UITEST_DEFAULT_appearanceMode"] = "light"
        app.launchEnvironment["PESTO_UITEST_DEFAULT_linkPreviewsEnabled"] = "false"
        for (key, value) in extraEnv {
            app.launchEnvironment[key] = value
        }
        return app
    }

    func launchBenchApp(
        seed: String = "realistic",
        extraEnv: [String: String] = [:]
    )
    -> XCUIApplication {
        let app = makeBenchApp(seed: seed, extraEnv: extraEnv)
        app.launch()
        let ready = app.descendants(matching: .any)[MobileAccessibilityID.benchReady].firstMatch
        XCTAssertTrue(
            ready.waitForExistence(timeout: 240),
            "Expected realistic seed to finish bootstrapping"
        )
        if seed == "realistic",
           let requestedRaw = app.launchEnvironment["PESTO_UITEST_REALISTIC_COUNT"],
           let requested = Int(requestedRaw),
           let reported = (ready.value as? String).flatMap(Int.init)
        {
            let expectedFloor = Int(Double(requested) * 0.90)
            XCTAssertGreaterThanOrEqual(
                reported, expectedFloor,
                "Expected realistic seed count >= \(expectedFloor) for requested \(requested), got \(reported)"
            )
        }
        return app
    }

    func mainGrid(in app: XCUIApplication) -> XCUIElement {
        let collection = app.collectionViews[MobileAccessibilityID.clipGrid].firstMatch
        if collection.exists { return collection }
        let vertical = app.scrollViews[MobileAccessibilityID.clipScrollView].firstMatch
        if vertical.exists { return vertical }
        return app.scrollViews.containing(.any, identifier: MobileAccessibilityID.clipGrid).firstMatch
    }

    func screenDragPoints(
        for grid: XCUIElement,
        in app: XCUIApplication,
        lowFraction: Double = 0.84,
        highFraction: Double = 0.16
    )
    -> (bottom: XCUICoordinate, top: XCUICoordinate) {
        let appFrame = app.frame
        let gridFrame = grid.frame
        guard appFrame.width > 0, appFrame.height > 0, gridFrame.height > 0 else {
            return (
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: lowFraction)),
                app.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: highFraction))
            )
        }
        let midX = (gridFrame.midX - appFrame.minX) / appFrame.width
        let lowY = (gridFrame.minY + gridFrame.height * lowFraction - appFrame.minY) / appFrame.height
        let highY = (gridFrame.minY + gridFrame.height * highFraction - appFrame.minY) / appFrame.height
        return (
            app.coordinate(withNormalizedOffset: CGVector(dx: midX, dy: lowY)),
            app.coordinate(withNormalizedOffset: CGVector(dx: midX, dy: highY))
        )
    }

    func logDeviceContext(_ tag: String) {
        let thermal = switch ProcessInfo.processInfo.thermalState {
        case .nominal: "nominal"
        case .fair: "fair"
        case .serious: "serious"
        case .critical: "critical"
        @unknown default: "unknown"
        }
        let maxFPS = UIScreen.main.maximumFramesPerSecond
        let lowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        NSLog("IOS_BENCH_CONTEXT[%@] thermal=%@ maxFPS=%ld lowPower=%d", tag, thermal, maxFPS, lowPower ? 1 : 0)
    }

    func withoutIdleAnimationWait(in app: XCUIApplication, _ work: () -> Void) {
        let key = "idleAnimationWaitEnabled"
        let setter = NSSelectorFromString("setIdleAnimationWaitEnabled:")
        let previous = app.responds(to: setter) ? (app.value(forKey: key) as? Bool) : nil
        if previous != nil { app.setValue(false, forKey: key) }
        defer {
            if let previous { app.setValue(previous, forKey: key) }
        }
        work()
    }

    func dismissSearch(in app: XCUIApplication) {
        let btn = app.buttons.matching(NSPredicate(format: "label IN %@", ["close", "Cancel"])).firstMatch
        if btn.exists { btn.tap() }
    }

    func dismissDetails(in app: XCUIApplication) {
        let detail = app.descendants(matching: .any)[MobileAccessibilityID.clipDetail].firstMatch
        let done = app.buttons[MobileAccessibilityID.clipDetailDone].firstMatch
        if done.waitForExistence(timeout: 2) {
            done.tap()
        } else {
            let fallback = app.buttons["Done"].firstMatch
            if fallback.exists { fallback.tap() } else { app.swipeDown() }
        }
        _ = detail.waitForNonExistence(timeout: 5)
    }

    func openDetails(of card: XCUIElement, in app: XCUIApplication) {
        withoutIdleAnimationWait(in: app) {
            card.press(forDuration: 0.9)
            let editItem = app.buttons["Edit"].firstMatch
            let detailsItem = app.buttons["Details"].firstMatch
            let found = editItem.waitForExistence(timeout: 5) || detailsItem.waitForExistence(timeout: 1)
            XCTAssertTrue(found, "Expected Edit or Details in card context menu")
            (editItem.exists ? editItem : detailsItem).tap()
        }
        let detail = app.descendants(matching: .any)[MobileAccessibilityID.clipDetail].firstMatch
        XCTAssertTrue(detail.waitForExistence(timeout: 5), "Expected Clip Details sheet to open")
    }

    func test_01_whenScrollingRealisticGridFast_thenDecelerationHitchesAndMemoryAreMeasured() {
        ensureSeedPrimed()
        waitForNominalThermalState()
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

    /// Aggressive rapid thumb flicks that interrupt prior deceleration mid-flight (`idleAnimationWaitEnabled = false`).
    /// Uses screen-space `app.coordinate` computed once from `grid.frame` to avoid XCUITest accessibility IPC overhead.
    func test_02_whenFlickingAggressivelyInterrupted_thenHighVelocityScrollHitchesAreMeasured() {
        ensureSeedPrimed()
        waitForNominalThermalState()
        logDeviceContext("test_02_interrupted_light")
        let app = launchBenchApp()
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

    func test_03_whenDraggingRealisticGridContinuously_thenDragSmoothnessAndCPUAreMeasured() {
        ensureSeedPrimed()
        waitForNominalThermalState()
        let app = launchBenchApp()
        let grid = mainGrid(in: app)
        XCTAssertTrue(grid.waitForExistence(timeout: 10))
        let low = grid.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.80))
        let high = grid.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.20))
        let thumbDrag = XCUIGestureVelocity(650)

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
            low.press(forDuration: 0.02, thenDragTo: high, withVelocity: thumbDrag, thenHoldForDuration: 0.05)
            low.press(forDuration: 0.02, thenDragTo: high, withVelocity: thumbDrag, thenHoldForDuration: 0.05)
            high.press(forDuration: 0.02, thenDragTo: low, withVelocity: thumbDrag, thenHoldForDuration: 0.05)
            high.press(forDuration: 0.02, thenDragTo: low, withVelocity: thumbDrag, thenHoldForDuration: 0.05)
        }
    }

    func test_04_whenTappingToCopyBurst_thenCopyFlashAndGridInvalidationAreMeasured() {
        let app = launchBenchApp(extraEnv: MobileUITestCase.copiesOnTap)
        let cards = app.descendants(matching: .any).matching(identifier: MobileAccessibilityID.clipCard)
        XCTAssertTrue(cards.firstMatch.waitForExistence(timeout: 10))
        // Skip index 3 (.file) so copy taps stay on copyable picture/link/JSON/diff cards in the top rows.
        let indices = [0, 1, 2, 4]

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
            for idx in indices where idx < cards.count {
                cards.element(boundBy: idx).tap()
            }
        }
    }

    func test_05_whenSwitchingCollections_thenTransitionLatencyAndMemoryAreMeasured() {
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

    func test_06_whenSearchingAndScrollingResults_thenLiveFilterAndScrollAreMeasured() {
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
            searchField.tap()
            searchField.typeText("basil")
            if clear.waitForExistence(timeout: 2) { clear.tap() }
            dismissSearch(in: app)
        }
    }

    func test_07_whenAskingPestoInSearch_thenNaturalLanguageFilterLatencyIsMeasured() throws {
        let app = launchBenchApp()
        let searchField = app.searchFields.firstMatch
        guard searchField.waitForExistence(timeout: 10) else {
            XCTFail("Expected search field")
            return
        }
        searchField.tap()
        searchField.typeText("code from last week")
        let probeAsk = app.buttons[MobileAccessibilityID.askChip].firstMatch
        let hasAskChip = probeAsk.waitForExistence(timeout: 3)
        let clear = searchField.buttons["Clear text"].firstMatch
        if clear.exists { clear.tap() }
        dismissSearch(in: app)
        guard hasAskChip else {
            throw XCTSkip("Ask Pesto chip unavailable on this device")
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
            searchField.typeText("code from last week")
            let askChip = app.buttons[MobileAccessibilityID.askChip].firstMatch
            XCTAssertTrue(askChip.waitForExistence(timeout: 3))
            askChip.tap()
            let askedChip = app.buttons[MobileAccessibilityID.askedChip].firstMatch
            XCTAssertTrue(askedChip.waitForExistence(timeout: 15), "Expected Ask Pesto filter chip to apply")
            askedChip.tap()
            if clear.exists { clear.tap() }
            dismissSearch(in: app)
        }
    }

    func test_08_whenTogglingMultiSelect_thenSelectionCycleIsMeasured() {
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
            let pickCount = min(4, cards.count)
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
}
