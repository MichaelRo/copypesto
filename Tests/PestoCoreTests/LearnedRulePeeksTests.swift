// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore

@Suite("What Show puts on the learned-rules list")
struct LearnedRulePeeksTests {
    @Test("an answer that arrives after the History Lock is dropped, with everything shown before it")
    func whenTheHistoryLocksDuringAuthentication_thenTheTextIsNotShown() {
        var peeks = LearnedRulePeeks()
        peeks.record(.notInHistory, for: "a", historyLocked: false)

        peeks.record(.text("hunter2", clipID: UUID()), for: "b", historyLocked: true)

        #expect(peeks["b"] == nil)
        #expect(peeks.isEmpty)
    }

    @Test("an unlocked answer is shown until Hide, and a refused one shows nothing")
    func whenUnlocked_thenTheTextIsShownUntilHide() {
        var peeks = LearnedRulePeeks()
        let clip = UUID()
        peeks.record(.text("hunter2", clipID: clip), for: "b", historyLocked: false)
        peeks.record(.notAuthenticated, for: "c", historyLocked: false)

        #expect(peeks["b"] == .text("hunter2", clipID: clip))
        #expect(peeks["c"] == nil)
        peeks.hide("b")
        #expect(peeks.isEmpty)
    }

    @Test("a forgotten rule's text goes with it")
    func whenARuleIsForgotten_thenItsTextIsDropped() {
        var peeks = LearnedRulePeeks()
        peeks.record(.notInHistory, for: "a", historyLocked: false)
        peeks.record(.notInHistory, for: "b", historyLocked: false)

        peeks.keep(only: ["b"])

        #expect(peeks["a"] == nil)
        #expect(peeks["b"] == .notInHistory)
    }
}
