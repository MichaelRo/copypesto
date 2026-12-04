// SPDX-License-Identifier: MIT
import Testing
@testable import PestoCore

/// The lid lift (ADR 0101) is a small state machine.
///
/// States: `idle` and `lifting`. Transitions: `idle` goes to `lifting` on a stored clip that the conditions allow and
/// that comes at least 400 ms after the previous lift began (the lift lasts 244 ms, so none is running by then);
/// `lifting` goes to `idle` on `finish` (the last step ran)
/// or `cancel` (a state change, Reduce Motion). Every other stored clip changes nothing and returns no steps.
/// Invariants: the schedule starts at 0 and strictly increases, and its only `rest` step is the last one; no two lifts
/// begin within 400 ms of each other, a cancelled one included; a refused signal opens no window; a lift never
/// starts while a condition forbids it.
@Suite("The menu bar lid lift")
struct MenuBarLidLiftTests {
    private let start = ContinuousClock.now
    private func at(_ milliseconds: Int) -> ContinuousClock.Instant {
        start.advanced(by: .milliseconds(milliseconds))
    }

    @Test("the schedule is three lifted frames, then the resting image, at 0, 40, 200 and 244 ms")
    func whenScheduleIsRead_thenItIsTheApprovedOne() {
        #expect(MenuBarLidLift.steps == [
            .init(frame: .rising, offset: .milliseconds(0)),
            .init(frame: .peak, offset: .milliseconds(40)),
            .init(frame: .settling, offset: .milliseconds(200)),
            .init(frame: .rest, offset: .milliseconds(244))
        ])
    }

    @Test("the schedule begins at zero, only grows and ends on the resting image, and only there")
    func whenScheduleIsRead_thenItIsOrderedAndEndsAtRest() {
        let steps = MenuBarLidLift.steps
        #expect(steps.first?.offset == .zero)
        #expect(steps.last?.frame == .rest)
        #expect(steps.dropLast().allSatisfy { $0.frame != .rest })
        #expect(zip(steps, steps.dropFirst()).allSatisfy { $0.offset < $1.offset })
    }

    @Test("a lift ends before the next one may begin, so two never overlap")
    func whenScheduleIsRead_thenItFitsInsideTheCoalescingWindow() throws {
        let last = try #require(MenuBarLidLift.steps.last)
        #expect(last.offset < MenuBarLidLift.minimumInterval)
    }

    @Test("a stored clip with nothing in the way starts a lift")
    func whenClipIsStoredAndAllowed_thenLifts() {
        var lift = MenuBarLidLift()
        let firstLift = lift.clipStored(at: at(0), conditions: .init())
        #expect(firstLift == MenuBarLidLift.steps)
        #expect(lift.phase == .lifting)
    }

    @Test("each reason to stay still stops the lift", arguments: [
        MenuBarLidLift.Conditions(reduceMotion: true),
        .init(historyLocked: true),
        .init(contentHidden: true),
        .init(capturePaused: true),
        .init(menuOpen: true),
        .init(iconOnScreen: false)
    ])
    func whenAConditionForbids_thenNoLift(conditions: MenuBarLidLift.Conditions) {
        var lift = MenuBarLidLift()
        let refused = lift.clipStored(at: at(0), conditions: conditions)
        #expect(refused == nil)
        #expect(lift.phase == .idle)
    }

    @Test("a refused signal does not open a coalescing window")
    func whenSignalIsRefused_thenTheNextAllowedOneLifts() {
        var lift = MenuBarLidLift()
        let refusedWithMenuOpen = lift.clipStored(at: at(0), conditions: .init(menuOpen: true))
        #expect(refusedWithMenuOpen == nil)
        let liftAfterRefusal = lift.clipStored(at: at(10), conditions: .init())
        #expect(liftAfterRefusal != nil)
    }

    @Test("a copy while the lid is moving is part of the same lift")
    func whenClipIsStoredMidLift_thenNoSecondLift() {
        var lift = MenuBarLidLift()
        _ = lift.clipStored(at: at(0), conditions: .init())
        let coalesced = lift.clipStored(at: at(100), conditions: .init())
        #expect(coalesced == nil)
        #expect(lift.phase == .lifting)
    }

    @Test("a burst inside 400 ms is one lift, even after the lid has settled")
    func whenBurstFinishesInside400ms_thenStillOneLift() {
        var lift = MenuBarLidLift()
        _ = lift.clipStored(at: at(0), conditions: .init())
        lift.finish()
        #expect(lift.phase == .idle)
        let justInsideWindow = lift.clipStored(at: at(399), conditions: .init())
        #expect(justInsideWindow == nil)
        let atWindowEnd = lift.clipStored(at: at(400), conditions: .init())
        #expect(atWindowEnd != nil)
    }

    @Test("a lift cancelled by a state change says to restore the image")
    func whenCancelledMidLift_thenRestoreIsRequested() {
        var lift = MenuBarLidLift()
        _ = lift.clipStored(at: at(0), conditions: .init())
        let cancelledWhileLifting = lift.cancel()
        #expect(cancelledWhileLifting)
        #expect(lift.phase == .idle)
    }

    @Test("cancelling when nothing is moving asks for nothing")
    func whenCancelledWhileIdle_thenNothingToRestore() {
        var lift = MenuBarLidLift()
        let cancelledWhileIdle = lift.cancel()
        #expect(!cancelledWhileIdle)
        _ = lift.clipStored(at: at(0), conditions: .init())
        lift.finish()
        let cancelledAgain = lift.cancel()
        #expect(!cancelledAgain)
    }

    @Test("a cancelled lift still holds its 400 ms window")
    func whenCancelled_thenNoLiftBeginsInsideTheWindow() {
        var lift = MenuBarLidLift()
        _ = lift.clipStored(at: at(0), conditions: .init())
        _ = lift.cancel()
        let insideKeptWindow = lift.clipStored(at: at(200), conditions: .init())
        #expect(insideKeptWindow == nil)
        let afterKeptWindow = lift.clipStored(at: at(400), conditions: .init())
        #expect(afterKeptWindow != nil)
    }

    @Test("a finish that arrives after a cancel changes nothing")
    func whenFinishFollowsCancel_thenStillIdle() {
        var lift = MenuBarLidLift()
        _ = lift.clipStored(at: at(0), conditions: .init())
        _ = lift.cancel()
        lift.finish()
        #expect(lift.phase == .idle)
        let nextLift = lift.clipStored(at: at(500), conditions: .init())
        #expect(nextLift != nil)
    }
}
