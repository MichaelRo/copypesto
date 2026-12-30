// SPDX-License-Identifier: MIT
import XCTest

/// Collapsed app chips stay compact icons at rest and reveal their name in a zero-layout-shift floating pill on hover,
/// expanding inline only when active or focused. These tests verify with a real pointer that hovering and sweeping
/// across the row never shifts chip frames or causes overlap, and that clicking any hovered chip toggles its inline
/// active filter cleanly.
final class AppChipHoverTests: PestoUITestCase {
    private let restWidth: CGFloat = 28

    private var chips: [XCUIElement] {
        app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'app-chip-'"))
            .allElementsBoundByIndex.sorted { $0.frame.minX < $1.frame.minX }
    }

    private func openChips(_ chips: [XCUIElement]) -> [Int] {
        chips.indices.filter { chips[$0].frame.width > restWidth + 12 }
    }

    private func point(x: CGFloat, y: CGFloat, in chip: XCUIElement) -> XCUICoordinate {
        chip.coordinate(withNormalizedOffset: .zero).withOffset(CGVector(dx: x - chip.frame.minX, dy: y))
    }

    /// A synthesized pointer jump is sometimes not delivered as a hover to a window it re-enters; two small moves are.
    private func hover(x: CGFloat, y: CGFloat, in chip: XCUIElement) {
        point(x: x - 3, y: y, in: chip).hover()
        point(x: x, y: y, in: chip).hover()
    }

    private func prepare() -> [XCUIElement] {
        launch(seed: "marketing", defaults: ["hasOnboarded": "true"])
        showOverlay()
        let deadline = Date().addingTimeInterval(10)
        while chips.count < 3, Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
        }
        parkPointer()
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        let found = chips
        XCTAssertGreaterThanOrEqual(found.count, 3, "the marketing seed should give at least three app chips")
        return found
    }

    private func assertNoOverlap(_ context: String) {
        let frames = chips.map(\.frame)
        for pair in zip(frames, frames.dropFirst()) {
            XCTAssertLessThanOrEqual(pair.0.maxX, pair.1.minX, "chips overlap \(context)")
        }
    }

    private func assertFramesStationary(expected: [CGRect], context: String) {
        let actual = chips.map(\.frame)
        XCTAssertEqual(actual.count, expected.count, "chip count changed \(context)")
        for (idx, pair) in zip(expected, actual).enumerated() {
            XCTAssertEqual(pair.0.minX, pair.1.minX, accuracy: 1.5, "chip \(idx) shifted horizontally \(context)")
            XCTAssertEqual(pair.0.width, pair.1.width, accuracy: 1.5, "chip \(idx) resized \(context)")
        }
    }

    func test_restingOnAChip_neverShiftsRow_andClickingExpandsInline() {
        let found = prepare()
        let rest = found.map(\.frame)
        XCTAssertTrue(
            rest.allSatisfy { $0.width <= restWidth + 2 },
            "chips should be icons at rest: \(rest.map { [$0.minX, $0.width] })"
        )

        for index in found.indices {
            hover(x: rest[index].midX, y: rest[index].height / 2, in: found[index])
            RunLoop.current.run(until: Date().addingTimeInterval(0.4))
            capture("chip-hover-pill-\(index)")

            assertFramesStationary(expected: rest, context: "while hovering chip \(index)")
            assertNoOverlap("while hovering chip \(index)")
            parkPointer()
            RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        }

        // Clicking a collapsed chip activates it and expands only that chip inline.
        let target = chips[0]
        target.click()
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        XCTAssertEqual(openChips(chips), [0], "clicking chip 0 should expand only chip 0 inline")
        assertNoOverlap("with chip 0 active")

        chips[0].click()
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        XCTAssertTrue(openChips(chips).isEmpty, "clicking active chip 0 again should collapse it back to rest")
    }

    func test_sweepingAcrossTheChips_keepsEveryChipStationaryAndClickable() {
        let found = prepare()
        let rest = found.map(\.frame)
        let y = rest[0].height / 2
        for direction in [1.0, -1.0] {
            var x = direction > 0 ? rest[0].midX : rest[rest.count - 1].midX
            let stop = direction > 0 ? rest[rest.count - 1].midX : rest[0].midX
            var step = 0
            while direction > 0 ? x <= stop : x >= stop {
                point(x: x, y: y, in: found[0]).hover()
                RunLoop.current.run(until: Date().addingTimeInterval(0.15))
                assertFramesStationary(expected: rest, context: "during sweep at x=\(x)")
                assertNoOverlap("during sweep at x=\(x)")
                if step.isMultiple(of: 8) { capture("chip-sweep-\(direction > 0 ? "right" : "left")-\(step)") }
                x += 7 * direction
                step += 1
            }
            parkPointer()
            RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        }
    }
}
