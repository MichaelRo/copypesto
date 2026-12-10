// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore

/// The keyboard's Ask (ADR 0116). States: idle, asking(question). Ask moves to asking and replaces any question in
/// flight; an answer for the current question applies once and returns to idle; cancel (an edit, the page closing,
/// the keyboard hiding, the set going away, a pick) returns to idle and no earlier answer may apply after it.
@Suite("The keyboard's Ask applies only the answer to the question still being asked")
@MainActor
struct KeyboardAskTests {
    private actor Answers {
        private var waiting: [String: CheckedContinuation<AskPestoQuery, Never>] = [:]

        func interpret(_ question: String) async -> AskPestoQuery {
            await withCheckedContinuation { waiting[question] = $0 }
        }

        func answer(_ question: String, with query: AskPestoQuery) async {
            while waiting[question] == nil {
                await Task.yield()
            }
            waiting.removeValue(forKey: question)?.resume(returning: query)
        }
    }

    private final class Applied {
        var queries: [AskPestoQuery] = []
    }

    private let links = AskPestoQuery(keywords: "", types: [.url], range: .today)
    private let address = AskPestoQuery(keywords: "address", types: [], range: .week)

    private func asker(_ answers: Answers) -> KeyboardAsk {
        KeyboardAsk { question, _ in await answers.interpret(question) }
    }

    @Test("an answer applies once, and the machine is idle again")
    func whenTheAnswerArrives_thenItAppliesOnce() async {
        let answers = Answers()
        let ask = asker(answers)
        let applied = Applied()
        let task = ask.ask("links from today", asksWithModel: false) { applied.queries.append($0) }
        #expect(ask.state == .asking(question: "links from today"))

        await answers.answer("links from today", with: links)
        await task?.value
        #expect(applied.queries == [links])
        #expect(ask.state == .idle)
    }

    @Test("an answer that arrives after a cancel never applies")
    func whenCancelledBeforeTheAnswer_thenNothingApplies() async {
        let answers = Answers()
        let ask = asker(answers)
        let applied = Applied()
        let task = ask.ask("links from today", asksWithModel: false) { applied.queries.append($0) }

        ask.cancel()
        #expect(ask.state == .idle)
        await answers.answer("links from today", with: links)
        await task?.value
        #expect(applied.queries.isEmpty)
        #expect(ask.state == .idle)
    }

    @Test("a new question replaces the one in flight: only the new answer applies, whatever order they arrive in")
    func whenAskedAgain_thenOnlyTheLatestAnswerApplies() async {
        let answers = Answers()
        let ask = asker(answers)
        let applied = Applied()
        let first = ask.ask("links from today", asksWithModel: false) { applied.queries.append($0) }
        let second = ask.ask("the address from last week", asksWithModel: false) { applied.queries.append($0) }
        #expect(ask.state == .asking(question: "the address from last week"))

        await answers.answer("the address from last week", with: address)
        await second?.value
        await answers.answer("links from today", with: links)
        await first?.value
        #expect(applied.queries == [address])
        #expect(ask.state == .idle)
    }

    @Test("a stale answer that arrives while a newer question waits leaves it asking")
    func whenAStaleAnswerArrives_thenTheNewerQuestionStillWaits() async {
        let answers = Answers()
        let ask = asker(answers)
        let applied = Applied()
        let first = ask.ask("links from today", asksWithModel: false) { applied.queries.append($0) }
        let second = ask.ask("the address from last week", asksWithModel: false) { applied.queries.append($0) }

        await answers.answer("links from today", with: links)
        await first?.value
        #expect(applied.queries.isEmpty)
        #expect(ask.state == .asking(question: "the address from last week"))

        await answers.answer("the address from last week", with: address)
        await second?.value
        #expect(applied.queries == [address])
    }

    @Test("blank words ask nothing")
    func whenTheQuestionIsBlank_thenNothingIsAsked() {
        let ask = asker(Answers())
        #expect(ask.ask("   ", asksWithModel: false) { _ in Issue.record("applied") } == nil)
        #expect(ask.state == .idle)
    }

    @Test("the question is asked trimmed")
    func whenTheQuestionHasSpaces_thenItIsTrimmed() async {
        let answers = Answers()
        let ask = asker(answers)
        let task = ask.ask("  links from today \n", asksWithModel: false) { _ in }
        #expect(ask.state == .asking(question: "links from today"))
        await answers.answer("links from today", with: links)
        await task?.value
    }

    private final class Device {
        var availability = AIAvailability.available
    }

    private actor Models {
        private(set) var used: [Bool] = []

        func note(_ usesModel: Bool) {
            used.append(usesModel)
        }
    }

    @Test("the model is used only with Pesto's switch on and a device that can run it, as each question is asked")
    func whenChoosingTheInterpreter_thenBothMustAllow() async {
        let device = Device()
        let models = Models()
        let ask = KeyboardAsk(
            interpret: { _, usesModel in
                await models.note(usesModel)
                return AskPestoQuery(keywords: "", types: [], range: .all)
            },
            availability: { device.availability }
        )
        for (isOn, system) in [
            (true, AIAvailability.available), (false, .available),
            (true, .unavailable(.deviceNotEligible)), (false, .unavailable(.modelNotReady))
        ] {
            device.availability = system
            await ask.ask("links", asksWithModel: isOn) { _ in }?.value
        }
        #expect(await models.used == [true, false, false, false])
    }

    @Test("with the model off, the rules answer")
    func whenTheModelIsOff_thenTheRulesAnswer() async {
        let ask = KeyboardAsk(availability: { .available })
        let applied = Applied()
        let task = ask.ask("links from today", asksWithModel: false) { applied.queries.append($0) }
        await task?.value
        #expect(applied.queries == [RuleBasedQueryInterpreter().interpret("links from today")])
    }
}
