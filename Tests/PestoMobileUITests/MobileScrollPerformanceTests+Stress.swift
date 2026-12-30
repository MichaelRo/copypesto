// SPDX-License-Identifier: MIT
import Synchronization
import UIKit
import XCTest

extension MobileScrollPerformanceTests {
    /// Very long, fast, sustained downward scroll across the full 5,000-clip complicated library, split into 4
    /// sequential quartiles (Q1..Q4, 15 fast 6,500 pt/s flicks each = 60 uninterrupted downward flicks). Each quartile
    /// lets deceleration settle at its end so `Scroll_Deceleration` closes cleanly inside its measured iteration.
    func test_22_whenSustainedFastDownwardScrollingFullLibrary_thenDistanceDegradationIsMeasured() {
        ensureSeedPrimed()
        waitForNominalThermalState()
        logDeviceContext("test_22_sustained_downward_start")
        let app = launchBenchApp()
        let grid = mainGrid(in: app)
        XCTAssertTrue(grid.waitForExistence(timeout: 10))
        let initialLeadingLabel = app.descendants(matching: .any)[MobileAccessibilityID.clipCard].firstMatch.label
        // Keep vertical swipe bounds well clear of the Dynamic Island / nav bar and bottom home indicator.
        let points = screenDragPoints(for: grid, in: app, lowFraction: 0.80, highFraction: 0.20)
        let sustainedFlick = XCUIGestureVelocity(6500)

        var iteration = 0
        let options = XCTMeasureOptions()
        options.iterationCount = 4
        measure(
            metrics: [
                XCTOSSignpostMetric.scrollDecelerationMetric,
                XCTOSSignpostMetric.scrollDraggingMetric,
                XCTCPUMetric(application: app),
                XCTMemoryMetric(application: app)
            ],
            options: options
        ) {
            iteration += 1
            let flickCount = iteration == 1 ? 1 : 15
            logDeviceContext("test_22_sustained_iter\(iteration)_flicks\(flickCount)")
            withoutIdleAnimationWait(in: app) {
                for _ in 0..<flickCount {
                    points.bottom.press(
                        forDuration: 0.008, thenDragTo: points.top,
                        withVelocity: sustainedFlick, thenHoldForDuration: 0.0
                    )
                }
                RunLoop.current.run(until: Date().addingTimeInterval(2.6))
            }
        }
        let finalLeadingLabel = app.descendants(matching: .any)[MobileAccessibilityID.clipCard].firstMatch.label
        XCTAssertNotEqual(finalLeadingLabel, initialLeadingLabel, "Expected sustained scroll to advance past top clips")
        logDeviceContext("test_22_sustained_downward_end")
    }

    /// Scrolls inside a manual collection (`Work`) where `CollectionClipDropTarget` (PR #552/#553) attaches `.onDrop`,
    /// 2× `.sensoryFeedback`, and reorder `.accessibilityActions` to every realized card.
    func test_23_whenScrollingManualCollectionWithReorderDropTargets_thenDropModifierOverheadIsMeasured() {
        ensureSeedPrimed()
        waitForNominalThermalState()
        logDeviceContext("test_23_manual_collection_drop_targets")
        let app = launchBenchApp()
        let workChip = app.buttons["Work"].firstMatch
        XCTAssertTrue(workChip.waitForExistence(timeout: 10), "Expected Work manual collection chip")
        workChip.tap()
        XCTAssertTrue(workChip.isSelected, "Expected Work manual collection chip to become selected")
        let grid = mainGrid(in: app)
        XCTAssertTrue(grid.waitForExistence(timeout: 10))
        let initialLeadingLabel = app.descendants(matching: .any)[MobileAccessibilityID.clipCard].firstMatch.label
        let points = screenDragPoints(for: grid, in: app, lowFraction: 0.85, highFraction: 0.15)
        let fastFlick = XCUIGestureVelocity(5500)
        var observedTravel = false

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
                for _ in 0..<6 {
                    points.bottom.press(
                        forDuration: 0.005, thenDragTo: points.top,
                        withVelocity: fastFlick, thenHoldForDuration: 0.0
                    )
                }
                if !observedTravel {
                    let midLabel = app.descendants(matching: .any)[MobileAccessibilityID.clipCard].firstMatch.label
                    if midLabel != initialLeadingLabel { observedTravel = true }
                }
                for _ in 0..<6 {
                    points.top.press(
                        forDuration: 0.005, thenDragTo: points.bottom,
                        withVelocity: fastFlick, thenHoldForDuration: 0.0
                    )
                }
            }
        }
        XCTAssertTrue(observedTravel, "Expected manual collection scroll to advance past initial cards")
    }

    /// Live `PestoKeyboard.appex` rapid large↔small collection switching (`All` ~680 clips ↔ `Tiny` 2 clips).
    func test_24_whenRapidlySwitchingLiveKeyboardCollections_thenLargeToSmallGlitchIsMeasured() throws {
        logDeviceContext("test_24_live_keyboard_collection_switch")
        let app = launchBenchApp(extraEnv: ["PESTO_UITEST_KEYBOARD_SANDBOX": "1"])
        let cleanedUp = Mutex(false)
        registerLiveKeyboardTeardown(for: app) { cleanedUp.withLock { $0 } }
        let readyEl = app.descendants(matching: .any)[MobileAccessibilityID.keyboardBenchSummary].firstMatch
        XCTAssertTrue(readyEl.waitForExistence(timeout: 60), "Expected live keyboard sandbox to initialize")
        XCTAssertTrue(
            readyEl.label.contains("LIVE_KB_SANDBOX_READY"),
            "Sandbox setup failed (refusing to touch real QuickInsert): \(readyEl.label)"
        )

        let card = app.descendants(matching: .any).matching(
            NSPredicate(
                format: "identifier == %@ AND label CONTAINS[c] %@",
                MobileAccessibilityID.clipCard, "Release 5 Checklist"
            )
        ).firstMatch
        XCTAssertTrue(card.waitForExistence(timeout: 8), "Expected pinned Release 5 Checklist card on screen")

        openDetails(of: card, in: app)
        let editor = app.textViews[MobileAccessibilityID.textEditor].firstMatch
        XCTAssertTrue(editor.waitForExistence(timeout: 5))
        let switched = switchToPestoKeyboard(in: app)
        try XCTSkipUnless(switched, "Pesto Keyboard is not enabled on this device")
        RunLoop.current.run(until: Date().addingTimeInterval(1.2))
        runLiveKeyboardCollectionSwitchRounds(in: app, switched: switched)

        restoreSystemKeyboard(in: app)
        dismissDetails(in: app)
        app.terminate()
        let readerApp = launchBenchApp(extraEnv: ["PESTO_UITEST_KEYBOARD_SANDBOX_READ": "1"])
        cleanedUp.withLock { $0 = true }
        let metricsEl = readerApp.descendants(matching: .any)[MobileAccessibilityID.keyboardBenchSummary].firstMatch
        XCTAssertTrue(metricsEl.waitForExistence(timeout: 30), "Expected live keyboard metrics readout")
        let reportAtt = XCTAttachment(string: metricsEl.label)
        reportAtt.name = "LiveKeyboardSwitchMetrics"
        reportAtt.lifetime = .keepAlways
        add(reportAtt)
    }

    private func visibleKeyboardChipCoord(_ name: String, in app: XCUIApplication) -> XCUICoordinate? {
        let appFrame = app.frame
        let minKeyboardY = appFrame.minY + appFrame.height * 0.5
        let matches = app.buttons.matching(NSPredicate(format: "label == %@", name)).allElementsBoundByIndex
        guard let element = matches.first(where: {
            $0.exists && $0.frame.minY >= minKeyboardY && $0.frame.width > 0
                && $0.frame.minX >= appFrame.minX && $0.frame.maxX <= appFrame.maxX
        }) else { return nil }
        let midX = (element.frame.midX - appFrame.minX) / appFrame.width
        let midY = (element.frame.midY - appFrame.minY) / appFrame.height
        return app.coordinate(withNormalizedOffset: CGVector(dx: midX, dy: midY))
    }

    private func runLiveKeyboardCollectionSwitchRounds(in app: XCUIApplication, switched: Bool) {
        let kbRight = app.coordinate(withNormalizedOffset: CGVector(dx: 0.85, dy: 0.82))
        let kbLeft = app.coordinate(withNormalizedOffset: CGVector(dx: 0.15, dy: 0.82))
        var switchCount = 0
        let clock = ContinuousClock()
        var tapLatenciesMs: [Double] = []

        if visibleKeyboardChipCoord("Tiny", in: app) == nil {
            let chipRight = app.coordinate(withNormalizedOffset: CGVector(dx: 0.82, dy: 0.66))
            let chipLeft = app.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.66))
            chipRight.press(forDuration: 0.05, thenDragTo: chipLeft)
        }
        let tinyCoord = visibleKeyboardChipCoord("Tiny", in: app)
        let allCoord = visibleKeyboardChipCoord("All", in: app)
        let chipFound = tinyCoord != nil && allCoord != nil

        withoutIdleAnimationWait(in: app) {
            for round in 0..<6 {
                kbRight.press(
                    forDuration: 0.005, thenDragTo: kbLeft,
                    withVelocity: XCUIGestureVelocity(4500), thenHoldForDuration: 0.0
                )
                if let tinyCoord {
                    let t0 = clock.now
                    tinyCoord.tap()
                    let shot = XCUIScreen.main.screenshot()
                    let dt = clock.now - t0
                    tapLatenciesMs.append(
                        Double(dt.components.seconds) * 1000.0
                            + Double(dt.components.attoseconds) / 1_000_000_000_000_000.0
                    )
                    let att = XCTAttachment(screenshot: shot)
                    att.name = "LiveKB_SwitchToTiny_Round\(round)"
                    att.lifetime = .keepAlways
                    add(att)
                    switchCount += 1
                }
                if let allCoord {
                    allCoord.tap()
                    switchCount += 1
                }
            }
        }
        let latencySummary = tapLatenciesMs.map { String(format: "%.1f", $0) }.joined(separator: ",")
        NSLog(
            "LIVE_KB_SWITCH switched=%d chipFound=%d taps=%d tinyTapAndShotMs=[%@]",
            switched ? 1 : 0, chipFound ? 1 : 0, switchCount, latencySummary
        )
        XCTAssertTrue(chipFound, "Expected both Tiny and All chips visible on Pesto Keyboard")
        XCTAssertEqual(switchCount, 12, "Expected 6 Tiny + 6 All live keyboard collection switches")
    }

    /// Interactive right-edge scroll bar thumb scrub across the 5,000-clip complicated library (reveals the scroll
    /// indicator, grabs the thumb, scrubs 0% → 100% → 0% to stress worst-case teleport pagination & image decoding).
    func test_25_whenScrubbingScrollBarRapidlyAcrossFullLibrary_thenTeleportScrubHitchesAndMemoryAreMeasured() {
        ensureSeedPrimed()
        waitForNominalThermalState()
        logDeviceContext("test_25_scrollbar_scrub_5k")
        let app = launchBenchApp()
        let grid = mainGrid(in: app)
        XCTAssertTrue(grid.waitForExistence(timeout: 10))
        let initialLeadingLabel = app.descendants(matching: .any)[MobileAccessibilityID.clipCard].firstMatch.label
        let appFrame = app.frame
        let gridFrame = grid.frame
        let nudgeStart = screenDragPoints(for: grid, in: app, lowFraction: 0.65, highFraction: 0.55)
        let barX = min(0.992, (gridFrame.maxX - 4 - appFrame.minX) / max(1, appFrame.width))
        let barTopY = (gridFrame.minY + gridFrame.height * 0.06 - appFrame.minY) / max(1, appFrame.height)
        let barBottomY = (gridFrame.minY + gridFrame.height * 0.88 - appFrame.minY) / max(1, appFrame.height)
        let barTop = app.coordinate(withNormalizedOffset: CGVector(dx: barX, dy: barTopY))
        let barBottom = app.coordinate(withNormalizedOffset: CGVector(dx: barX, dy: barBottomY))
        var observedTravel = false

        let options = XCTMeasureOptions()
        options.iterationCount = 3
        measure(
            metrics: [
                XCTOSSignpostMetric.scrollDraggingMetric,
                XCTOSSignpostMetric.scrollDecelerationMetric,
                XCTCPUMetric(application: app),
                XCTMemoryMetric(application: app)
            ],
            options: options
        ) {
            withoutIdleAnimationWait(in: app) {
                // Small nudge to reveal the right-edge scroll indicator, then grab the thumb and scrub to bottom.
                nudgeStart.bottom.press(forDuration: 0.01, thenDragTo: nudgeStart.top)
                barTop.press(
                    forDuration: 0.25, thenDragTo: barBottom,
                    withVelocity: XCUIGestureVelocity(900), thenHoldForDuration: 0.05
                )
                if !observedTravel {
                    let midLabel = app.descendants(matching: .any)[MobileAccessibilityID.clipCard].firstMatch.label
                    if midLabel != initialLeadingLabel { observedTravel = true }
                }
                // Scrub back up from bottom to top via the scroll thumb.
                barBottom.press(
                    forDuration: 0.25, thenDragTo: barTop,
                    withVelocity: XCUIGestureVelocity(900), thenHoldForDuration: 0.05
                )
            }
        }
        XCTAssertTrue(observedTravel, "Expected scroll-bar thumb scrub to advance past initial cards")
        logDeviceContext("test_25_scrollbar_scrub_end")
    }
}
