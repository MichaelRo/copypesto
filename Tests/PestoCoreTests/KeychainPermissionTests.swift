// SPDX-License-Identifier: MIT
import Testing
@testable import PestoCore

@Suite("Who may make macOS ask about the Keychain")
struct KeychainPermissionTests {
    @Test("only a read that the person said yes to may touch a locked keychain")
    func whenLocked_thenOnlyAnAskingReadTouchesIt() {
        #expect(!KeychainQuestions.mayTouch(isAsking: false, questions: 0, isUnlocked: { false }))
        #expect(KeychainQuestions.mayTouch(isAsking: true, questions: 1, isUnlocked: { false }))
        #expect(KeychainQuestions.mayTouch(isAsking: false, questions: 0, isUnlocked: { true }))
        #expect(KeychainQuestions.mayTouch(isAsking: false, questions: 0, isUnlocked: { nil }))
    }

    @Test("while a question is up nobody else touches the keychain, or waits for it to say if it is locked")
    func whenSomeoneAsks_thenOthersStayAway() {
        var looked = false
        let mayTouch = KeychainQuestions.mayTouch(isAsking: false, questions: 1) {
            looked = true
            return true
        }
        #expect(!mayTouch)
        #expect(!looked)
    }

    @Test("a yes covers the read it was given for and nothing after it")
    func whenTheReadEnds_thenSoDoesTheYes() {
        #expect(!KeychainQuestions.isAsking)
        #expect(KeychainQuestions.asking { KeychainQuestions.isAsking })
        #expect(!KeychainQuestions.isAsking)
    }
}
