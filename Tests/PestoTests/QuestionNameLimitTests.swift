// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import Pesto

@Suite("Make Question waits for the on-device model's name only so long (ADR 0120)")
struct QuestionNameLimitTests {
    @Test("a model that ignores cancellation is not waited for past the limit")
    func whenTheModelIsSlow_thenNoNameAfterTheLimit() async {
        let started = ContinuousClock.now
        let name = await AppState.questionName(
            in: "Hi Dana", selection: NSRange(location: 3, length: 4),
            using: { _, _ in
                await withCheckedContinuation { finished in
                    DispatchQueue.global().asyncAfter(deadline: .now() + 3) { finished.resume() }
                }
                return "first name"
            },
            limit: .milliseconds(100)
        )

        #expect(name == nil)
        #expect(ContinuousClock.now - started < .seconds(1))
    }

    @Test("a quick answer names the question")
    func whenTheModelAnswers_thenItsNameIsUsed() async {
        let name = await AppState.questionName(
            in: "Hi Dana", selection: NSRange(location: 3, length: 4),
            using: { _, _ in "First name." }, limit: .seconds(2)
        )

        #expect(name == "First name")
    }
}
