// SPDX-License-Identifier: MIT
import Testing
@testable import PestoCore

@Suite("StepNavigation: where the welcome and the setup window may jump")
struct StepNavigationTests {
    private func reached(through step: Int, of count: Int = 5) -> StepNavigation {
        var navigation = StepNavigation(stepCount: count)
        for _ in 1..<step {
            navigation.advance()
        }
        return navigation
    }

    @Test("a fresh flow is on step one and has reached only step one")
    func whenCreated_thenOnlyTheFirstStepIsReached() {
        let navigation = StepNavigation(stepCount: 3)

        #expect(navigation.current == 1)
        #expect(navigation.furthest == 1)
    }

    @Test("jumping to an earlier step that was reached moves there")
    func whenJumpingBackToAReachedStep_thenItMoves() {
        var navigation = reached(through: 4)

        let moved = navigation.jump(to: 2)

        #expect(moved)
        #expect(navigation.current == 2)
    }

    @Test("jumping forward again stays inside what was reached")
    func whenJumpingForwardWithinTheReach_thenItMoves() {
        var navigation = reached(through: 4)
        navigation.jump(to: 1)

        let moved = navigation.jump(to: 4)
        #expect(moved)
        #expect(navigation.current == 4)
    }

    @Test("jumping ahead of the furthest step reached is refused and changes nothing")
    func whenJumpingAheadOfTheFurthest_thenItIsRefused() {
        var navigation = reached(through: 2)

        let moved = navigation.jump(to: 3)

        #expect(!moved)
        #expect(navigation.current == 2)
        #expect(navigation.furthest == 2)
        #expect(!navigation.canJump(to: 5))
    }

    @Test("a step outside one to the count is never a target")
    func whenTheTargetIsOutOfRange_thenItIsRefused() {
        var navigation = reached(through: 3)

        let targets = [0, -1, 6].map { navigation.jump(to: $0) }
        #expect(targets == [false, false, false])
        #expect(navigation.current == 3)
    }

    @Test("going back never lowers the furthest step reached")
    func whenGoingBack_thenFurthestStays() {
        var navigation = reached(through: 4)

        navigation.retreat()
        navigation.jump(to: 1)

        #expect(navigation.furthest == 4)
    }

    @Test("advancing and retreating clamp at both ends")
    func whenSteppingPastAnEnd_thenItClamps() {
        var navigation = StepNavigation(stepCount: 3)
        let retreated = navigation.retreat()
        #expect(!retreated)
        #expect(navigation.current == 1)

        navigation.advance()
        navigation.advance()
        let advanced = navigation.advance()
        #expect(!advanced)
        #expect(navigation.current == 3)
        #expect(navigation.furthest == 3)
    }

    @Test("advancing raises the furthest step, and arriving at a step does too")
    func whenMovingOn_thenFurthestFollows() {
        var navigation = StepNavigation(stepCount: 3)

        navigation.advance()
        #expect(navigation.furthest == 2)

        navigation.arrive(at: 3)
        #expect(navigation.current == 3)
        #expect(navigation.furthest == 3)

        navigation.arrive(at: 1)
        #expect(navigation.current == 1)
        #expect(navigation.furthest == 3)
    }

    @Test("arriving at a step outside the flow clamps to it")
    func whenArrivingOutOfRange_thenItClamps() {
        var navigation = StepNavigation(stepCount: 3)

        navigation.arrive(at: 9)
        #expect(navigation.current == 3)
        navigation.arrive(at: -2)
        #expect(navigation.current == 1)
    }

    @Test("a screen reader's increment stops at the furthest step reached, and decrement at step one")
    func whenAdjusted_thenItStaysInTheReachedRange() {
        var navigation = reached(through: 3)
        navigation.jump(to: 1)

        let firstIncrement = navigation.adjust(.increment)
        let secondIncrement = navigation.adjust(.increment)
        #expect(firstIncrement && secondIncrement)
        #expect(navigation.current == 3)
        let pastTheReach = navigation.adjust(.increment)
        #expect(!pastTheReach)
        #expect(navigation.current == 3)

        let firstDecrement = navigation.adjust(.decrement)
        let secondDecrement = navigation.adjust(.decrement)
        #expect(firstDecrement && secondDecrement)
        let pastTheStart = navigation.adjust(.decrement)
        #expect(!pastTheStart)
        #expect(navigation.current == 1)
    }

    @Test("a flow of one step has nowhere to go")
    func whenThereIsOneStep_thenNothingMoves() {
        var navigation = StepNavigation(stepCount: 1)

        let advanced = navigation.advance()
        let retreated = navigation.retreat()
        let adjusted = navigation.adjust(.increment)
        #expect(!advanced && !retreated && !adjusted)
    }

    @Test("a long, mostly horizontal drag is a swipe, and a vertical or short one is not")
    func whenDragged_thenOnlyAHorizontalDragSwipes() {
        #expect(StepSwipe(width: -120, height: 10, rightToLeft: false) == .next)
        #expect(StepSwipe(width: 120, height: -10, rightToLeft: false) == .previous)
        #expect(StepSwipe(width: 40, height: 0, rightToLeft: false) == nil)
        #expect(StepSwipe(width: 100, height: 100, rightToLeft: false) == nil)
        #expect(StepSwipe(width: 90, height: 70, rightToLeft: false) == nil)
        #expect(StepSwipe(width: 10, height: 200, rightToLeft: false) == nil)
    }

    @Test("in a right-to-left layout the swipe directions flip")
    func whenRightToLeft_thenTheDirectionsFlip() {
        #expect(StepSwipe(width: 120, height: 0, rightToLeft: true) == .next)
        #expect(StepSwipe(width: -120, height: 0, rightToLeft: true) == .previous)
    }
}
