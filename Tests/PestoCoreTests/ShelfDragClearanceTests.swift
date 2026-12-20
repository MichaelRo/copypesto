// SPDX-License-Identifier: MIT
import CoreGraphics
import Testing
@testable import PestoCore

@Suite("The shelf gets out of the way of a dragged clip only once the pointer leaves it")
struct ShelfDragClearanceTests {
    private let panel = CGRect(x: 0, y: 100, width: 1500, height: 300)
    private let onCards = CGPoint(x: 400, y: 200)
    private let onChips = CGPoint(x: 400, y: 390)
    private let above = CGPoint(x: 400, y: 600)

    private func run(_ samples: [(CGPoint, Double)]) -> [ShelfDragClearance.Step] {
        var phase = ShelfDragClearance.Phase.insidePanel
        return samples.map { pointer, now in
            let step = ShelfDragClearance.step(pointer: pointer, panelFrame: panel, phase: phase, now: now)
            phase = step.phase
            return step
        }
    }

    @Test("at the start of a drag on a card the shelf stays visible and live")
    func whenDragStartsOnACard_thenLive() {
        let step = run([(onCards, 0)])[0]
        #expect(step.isLive)
        #expect(step.phase == .insidePanel)
    }

    @Test("moving up first reaches the collection chips with the shelf live all the way")
    func whenPointerGoesUpFirst_thenChipsStayLive() {
        let steps = run([(onCards, 0), (CGPoint(x: 400, y: 300), 0.02), (onChips, 0.04)])
        let live = steps.map(\.isLive)
        #expect(!live.contains(false))
        #expect(steps.allSatisfy { $0.phase == .insidePanel })
    }

    @Test("moving sideways first keeps the shelf live while inside the panel")
    func whenPointerGoesSidewaysFirst_thenLive() {
        let steps = run([(onCards, 0), (CGPoint(x: 900, y: 200), 0.02), (CGPoint(x: 900, y: 390), 0.04)])
        let live = steps.map(\.isLive)
        #expect(!live.contains(false))
    }

    @Test("leaving the panel clears the shelf so the app behind takes the drop")
    func whenPointerLeavesThePanel_thenCleared() {
        let step = run([(onCards, 0), (above, 0.05)])[1]
        #expect(!step.isLive)
        #expect(step.phase == .cleared())
    }

    @Test("after clearing, a fast downward sweep across the chip strip stays click-through")
    func whenSweepingFastAcrossChipsToReachAppBehind_thenStaysCleared() {
        let steps = run([
            (onCards, 0),
            (above, 0.05),
            (onChips, 0.10),
            (onChips, 0.15),
            (onCards, 0.18)
        ])
        #expect(!steps[2].isLive)
        #expect(!steps[3].isLive)
        #expect(!steps[4].isLive)
        #expect(steps[4].phase == .cleared())
    }

    @Test("after clearing, dwelling deliberately over the chip strip wakes the shelf and re-engages insidePanel")
    func whenLeftAndDwelledOnChips_thenLiveAndReentersInsidePanel() {
        let dwell = ShelfDragClearance.chipReentryDwell
        let steps = run([
            (onCards, 0),
            (above, 0.05),
            (onChips, 0.10),
            (onChips, 0.10 + dwell),
            (onCards, 0.10 + dwell + 0.02)
        ])
        #expect(!steps[2].isLive)
        #expect(steps[3].isLive)
        #expect(steps[3].phase == .insidePanel)
        #expect(steps[4].isLive)
        #expect(steps[4].phase == .insidePanel)
    }

    @Test("after re-engaging via chip dwell, leaving the panel again clears the shelf")
    func whenReenteredViaChipsAndLeftAgain_thenClearedAgain() {
        let dwell = ShelfDragClearance.chipReentryDwell
        let steps = run([
            (onCards, 0),
            (above, 0.05),
            (onChips, 0.10),
            (onChips, 0.10 + dwell),
            (onCards, 0.30),
            (above, 0.35),
            (onCards, 0.40)
        ])
        #expect(steps[3].isLive)
        #expect(!steps[5].isLive)
        #expect(steps[5].phase == .cleared())
        #expect(!steps[6].isLive)
        #expect(steps[6].phase == .cleared())
    }

    @Test("after clearing, coming back directly over the cards stays click-through")
    func whenLeftAndReturnedToCards_thenStaysCleared() {
        let steps = run([(onCards, 0), (above, 0.05), (onCards, 0.30)])
        #expect(!steps[2].isLive)
        #expect(steps[2].phase == .cleared())
    }

    @Test("a drag that starts outside the panel clears at once, then deliberate chip dwell wakes it")
    func whenPointerStartsOutside_thenClearedUntilChipReentry() {
        let dwell = ShelfDragClearance.chipReentryDwell
        let steps = run([
            (above, 0),
            (onCards, 0.05),
            (onChips, 0.10),
            (onChips, 0.10 + dwell),
            (onCards, 0.10 + dwell + 0.02)
        ])
        #expect(!steps[0].isLive)
        #expect(steps[0].phase == .cleared())
        #expect(!steps[1].isLive)
        #expect(!steps[2].isLive)
        #expect(steps[3].isLive)
        #expect(steps[3].phase == .insidePanel)
        #expect(steps[4].isLive)
    }
}

@Suite("The drag flag outlives the 3 second fallback while the button is down")
struct DragStateFallbackTests {
    @Test("a drag still held is checked again, not cleared")
    func whenButtonStillDown_thenCheckAgain() {
        #expect(DragStateFallback.decide(stillThisDrag: true, buttonDown: true) == .checkAgain)
    }

    @Test("a drag whose button is up is cleared")
    func whenButtonUp_thenClear() {
        #expect(DragStateFallback.decide(stillThisDrag: true, buttonDown: false) == .clear)
    }

    @Test("a newer drag or an already cleared one is left alone")
    func whenNotThisDrag_thenStop() {
        #expect(DragStateFallback.decide(stillThisDrag: false, buttonDown: true) == .stop)
        #expect(DragStateFallback.decide(stillThisDrag: false, buttonDown: false) == .stop)
    }
}
