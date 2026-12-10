// SPDX-License-Identifier: MIT
import Foundation
import PestoCore
import Synchronization
import Testing

@Suite("Make Question waits for the on-device model's name only so long (ADR 0120)")
struct QuestionNameLimitTests {
    /// A model call that ignores cancellation and answers only when the test opens it. Order, not a clock: thousands
    /// of tests run in parallel and starve the cooperative pool for seconds, so an elapsed-time check fails there.
    private final class ModelGate: Sendable {
        private let state = Mutex<(isOpen: Bool, waiting: CheckedContinuation<Void, Never>?)>((false, nil))

        func wait() async {
            await withCheckedContinuation { continuation in
                let resumeNow = state.withLock { gate in
                    if gate.isOpen { return true }
                    gate.waiting = continuation
                    return false
                }
                if resumeNow { continuation.resume() }
            }
        }

        func open() {
            let waiting = state.withLock { gate in
                gate.isOpen = true
                defer { gate.waiting = nil }
                return gate.waiting
            }
            waiting?.resume()
        }
    }

    @Test("a model that ignores cancellation is not waited for past the limit")
    func whenTheModelIsSlow_thenNoNameAfterTheLimit() async {
        let gate = ModelGate()
        // A backstop, so a wait for the model fails this test with the model's name instead of hanging the run.
        DispatchQueue.global().asyncAfter(deadline: .now() + 20) { gate.open() }

        let name = await QuestionNaming.name(
            in: "Hi Dana", selection: NSRange(location: 3, length: 4),
            using: { _, _ in
                await gate.wait()
                return "first name"
            },
            limit: .milliseconds(50)
        )

        #expect(name == nil, "the name came back while the model was still held, so the limit ended the wait")
        gate.open()
    }

    @Test("a quick answer names the question")
    func whenTheModelAnswers_thenItsNameIsUsed() async {
        let name = await QuestionNaming.name(
            in: "Hi Dana", selection: NSRange(location: 3, length: 4),
            using: { _, _ in "First name." }, limit: .seconds(30)
        )

        #expect(name == "First name")
    }
}
