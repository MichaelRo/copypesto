// SPDX-License-Identifier: MIT
import Testing
@testable import PestoCore

@Suite("ChipHoverIntent")
struct ChipHoverIntentTests {
    private let safari = "com.apple.Safari"
    private let notes = "com.apple.Notes"
    private let terminal = "com.apple.Terminal"

    @Test("resting on a chip opens its name only after the dwell")
    func whenPointerRests_thenNameOpensAfterTheDwell() {
        var intent = ChipHoverIntent<String>()

        intent.pointerMoved(over: safari, at: 0)
        intent.tick(at: ChipHoverIntent<String>.dwell - 0.01)
        #expect(intent.expanded == nil)

        intent.tick(at: ChipHoverIntent<String>.dwell + 0.01)
        #expect(intent.expanded == safari)
    }

    @Test("passing quickly over chips opens nothing")
    func whenPointerCrossesQuickly_thenNothingOpens() {
        var intent = ChipHoverIntent<String>()

        intent.pointerMoved(over: safari, at: 0)
        intent.pointerMoved(over: notes, at: 0.05)
        intent.pointerMoved(over: terminal, at: 0.10)
        intent.tick(at: 0.10 + ChipHoverIntent<String>.dwell - 0.01)

        #expect(intent.expanded == nil)
    }

    @Test("with a name open, moving to the next chip switches at once")
    func whenANameIsOpen_thenTheNextChipOpensImmediately() {
        var intent = ChipHoverIntent<String>()
        intent.pointerMoved(over: safari, at: 0)
        intent.tick(at: 1)

        intent.pointerMoved(over: notes, at: 1.02)

        #expect(intent.expanded == notes)
    }

    @Test("leaving the row closes the name only after a short grace")
    func whenPointerLeaves_thenNameClosesAfterGrace() {
        var intent = ChipHoverIntent<String>()
        intent.pointerMoved(over: safari, at: 0)
        intent.tick(at: 1)

        intent.pointerMoved(over: nil, at: 1.0)
        intent.tick(at: 1.0 + ChipHoverIntent<String>.grace - 0.01)
        #expect(intent.expanded == safari)

        intent.tick(at: 1.0 + ChipHoverIntent<String>.grace + 0.01)
        #expect(intent.expanded == nil)
    }

    @Test("coming back within the grace keeps the name open")
    func whenPointerReturnsInGrace_thenStaysOpen() {
        var intent = ChipHoverIntent<String>()
        intent.pointerMoved(over: safari, at: 0)
        intent.tick(at: 1)
        intent.pointerMoved(over: nil, at: 1.0)

        intent.pointerMoved(over: safari, at: 1.05)
        intent.tick(at: 2)

        #expect(intent.expanded == safari)
    }

    @Test("just after a name closes, the next chip opens without waiting again")
    func whenRecentlyClosed_thenNextChipOpensAtOnce() {
        var intent = ChipHoverIntent<String>()
        intent.pointerMoved(over: safari, at: 0)
        intent.tick(at: 1)
        intent.pointerMoved(over: nil, at: 1.0)
        intent.tick(at: 1.2)
        #expect(intent.expanded == nil)

        intent.pointerMoved(over: terminal, at: 1.3)

        #expect(intent.expanded == terminal)
    }

    @Test("after the warm window, the dwell applies again")
    func whenLongSinceClosed_thenDwellAppliesAgain() {
        var intent = ChipHoverIntent<String>()
        intent.pointerMoved(over: safari, at: 0)
        intent.tick(at: 1)
        intent.pointerMoved(over: nil, at: 1.0)
        intent.tick(at: 1.2)

        intent.pointerMoved(over: terminal, at: 1.2 + ChipHoverIntent<String>.warmWindow + 0.5)

        #expect(intent.expanded == nil)
    }

    @Test("nothing is pending when idle and nextDelay computes exact sleep-to-deadline duration")
    func whenIdleOrPending_thenNextDelayMatchesExactDeadline() {
        var intent = ChipHoverIntent<String>()
        #expect(!intent.isPending)
        #expect(intent.nextDelay(at: 0) == nil)

        intent.pointerMoved(over: safari, at: 10.0)
        #expect(intent.isPending)
        #expect(abs((intent.nextDelay(at: 10.0) ?? -1) - ChipHoverIntent<String>.dwell) < 0.0001)
        #expect(abs((intent.nextDelay(at: 10.06) ?? -1) - (ChipHoverIntent<String>.dwell - 0.06)) < 0.0001)

        intent.tick(at: 11.0)
        #expect(!intent.isPending)
        #expect(intent.nextDelay(at: 11.0) == nil)

        intent.pointerMoved(over: nil, at: 12.0)
        #expect(abs((intent.nextDelay(at: 12.0) ?? -1) - ChipHoverIntent<String>.grace) < 0.0001)
    }

    @Test("pruning drops missing chips while preserving a valid hover")
    func whenPruned_thenRemovedChipsClearAndRemainingStay() {
        var intent = ChipHoverIntent<String>()
        intent.pointerMoved(over: safari, at: 0)
        intent.tick(at: 1)
        #expect(intent.expanded == safari)

        intent.prune(keeping: [safari, notes])
        #expect(intent.expanded == safari)

        intent.prune(keeping: [notes])
        #expect(intent.expanded == nil)
    }
}
