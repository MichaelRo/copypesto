// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore

@Suite("iPhone and iPad habit tips: Add copies on open, and AutoFill after copying and leaving")
struct MobileHabitTipsTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin") ?? .gmt
        return calendar
    }()

    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func evidence(_ kind: UsageEvidence.Kind, perDay: [Int]) -> UsageEvidence {
        var evidence = UsageEvidence()
        for (daysAgo, count) in perDay.enumerated() {
            let day = calendar.date(byAdding: .day, value: -daysAgo, to: now) ?? now
            for _ in 0..<count {
                evidence.record(kind, at: day, calendar: calendar)
            }
        }
        return evidence
    }

    private func addCopies(
        _ evidence: UsageEvidence, addsOnOpen: Bool = false, shown: Bool = false, locked: Bool = false
    )
    -> Int? {
        MobileHabitTips.addCopiesOnOpen(
            evidence: evidence, addsCopiesOnOpen: addsOnOpen, alreadyShown: shown, isLocked: locked,
            now: now, calendar: calendar
        )
    }

    @Test("five Paste adds on three days offer Add copies on open, with the count")
    func whenFiveAddsOnThreeDays_thenOfferedWithCount() {
        #expect(addCopies(evidence(.copyAddedByHand, perDay: [3, 0, 2, 0, 4])) == 9)
    }

    @Test("too few adds or too few days offer nothing")
    func whenBelowEitherThreshold_thenNothing() {
        #expect(addCopies(evidence(.copyAddedByHand, perDay: [4, 0, 0])) == nil)
        #expect(addCopies(evidence(.copyAddedByHand, perDay: [9, 1])) == nil)
        #expect(addCopies(evidence(.copyAddedByHand, perDay: [1, 1, 1, 1])) == nil)
    }

    @Test("already on, already shown, or locked: nothing")
    func whenOnShownOrLocked_thenNothing() {
        let enough = evidence(.copyAddedByHand, perDay: [2, 2, 2])
        #expect(addCopies(enough) == 6)
        #expect(addCopies(enough, addsOnOpen: true) == nil)
        #expect(addCopies(enough, shown: true) == nil)
        #expect(addCopies(enough, locked: true) == nil)
    }

    @Test("other habits never count toward Add copies on open")
    func whenOnlyOtherKinds_thenNothing() {
        #expect(addCopies(evidence(.copiedThenLeft, perDay: [3, 3, 3])) == nil)
    }

    @Test("six copy-then-leave on three days offer the AutoFill tip, once, never locked or with Insert turned off")
    func whenCopiedThenLeftOften_thenAutoFillTip() {
        let enough = evidence(.copiedThenLeft, perDay: [2, 2, 2])
        let few = evidence(.copiedThenLeft, perDay: [5, 0, 0])
        func tip(_ evidence: UsageEvidence, shown: Bool = false, off: Bool = false, locked: Bool = false) -> Bool {
            MobileHabitTips.offersAutoFillTip(
                evidence: evidence, alreadyShown: shown, insertTurnedOff: off, isLocked: locked, now: now,
                calendar: calendar
            )
        }
        #expect(tip(enough))
        #expect(!tip(few))
        #expect(!tip(evidence(.copiedThenLeft, perDay: [6, 3])))
        #expect(!tip(enough, shown: true))
        #expect(!tip(enough, off: true))
        #expect(!tip(enough, locked: true))
        #expect(!tip(evidence(.copyAddedByHand, perDay: [2, 2, 2])))
    }
}
