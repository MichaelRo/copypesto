// SPDX-License-Identifier: MIT
import Foundation
import Synchronization
import Testing
@testable import PestoCore

@Suite("Who may make macOS ask about the Keychain")
struct KeychainPermissionTests {
    private final class Switch: Sendable {
        private let settings = Mutex<[Bool]>([])

        var history: [Bool] {
            settings.withLock { $0 }
        }

        func set(_ mayAsk: Bool) {
            settings.withLock { $0.append(mayAsk) }
        }
    }

    @Test("only a read that the person said yes to may touch a locked keychain")
    func whenLocked_thenOnlyAnAskingReadTouchesIt() {
        let gate = KeychainGate { _ in }
        #expect(gate.touch(isAsking: false, isUnlocked: { false }, { 1 }) == nil)
        #expect(gate.touch(isAsking: true, isUnlocked: { false }, { 1 }) == 1)
        #expect(gate.touch(isAsking: false, isUnlocked: { true }, { 1 }) == 1)
        #expect(gate.touch(isAsking: false, isUnlocked: { nil }, { 1 }) == 1)
    }

    @Test("while a question is up nobody else touches the keychain, or waits for it to say if it is locked")
    func whenSomeoneAsks_thenOthersStayAway() {
        let gate = KeychainGate { _ in }
        gate.beginQuestion()
        var looked = false
        let answer = gate.touch(isAsking: false, isUnlocked: {
            looked = true
            return true
        }, { 1 })
        #expect(answer == nil)
        #expect(!looked)
        gate.endQuestion()
        #expect(gate.touch(isAsking: false, isUnlocked: { true }, { 1 }) == 1)
    }

    @Test("macOS may ask only from the first question to the end of the last")
    func whenQuestionsOverlap_thenTheSwitchFollows() {
        let state = Switch()
        let gate = KeychainGate { state.set($0) }
        gate.beginQuestion()
        gate.beginQuestion()
        gate.endQuestion()
        #expect(state.history == [false, true, true])
        gate.endQuestion()
        #expect(state.history == [false, true, true, false])
    }

    @Test("a question waits for a silent read that is under way, which could otherwise put up a dialog")
    func whenASilentReadIsUnderWay_thenTheQuestionWaits() {
        let state = Switch()
        let gate = KeychainGate { state.set($0) }
        let hasStarted = DispatchSemaphore(value: 0)
        let isOpen = DispatchSemaphore(value: 0)
        let isOver: Bool? = gate.touch(isAsking: false, isUnlocked: { true }, {
            // A thread of its own: the global queue's threads can all be taken by the tests that run beside this one.
            Thread.detachNewThread {
                hasStarted.signal()
                gate.beginQuestion()
                isOpen.signal()
            }
            hasStarted.wait()
            return isOpen.wait(timeout: .now() + 0.1) == .success
        })
        #expect(isOver == false)
        #expect(isOpen.wait(timeout: .now() + 10) == .success)
        #expect(state.history == [false, true])
        gate.endQuestion()
    }

    @Test("a yes covers the read it was given for and nothing after it")
    func whenTheReadEnds_thenSoDoesTheYes() {
        #expect(!KeychainQuestions.isAsking)
        #expect(KeychainQuestions.asking { KeychainQuestions.isAsking })
        #expect(!KeychainQuestions.isAsking)
    }
}
