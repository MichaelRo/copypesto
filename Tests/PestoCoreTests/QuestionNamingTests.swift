// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore

@Suite("What a question made from selected text is called (ADR 0120)")
struct QuestionNamingTests {
    @Test(
        "the kind of value selected names the question when the on-device model cannot",
        arguments: [
            ("2026-12-10", "date"), ("December 10", "date"), ("dana@example.com", "email"),
            ("+1 415 555 0100", "phone"), ("https://copypesto.net", "link"), ("$40.00", "amount"),
            ("12,50 €", "amount"), ("48213", "number")
        ]
    )
    func whenSelectionHasAKind_thenItNamesTheQuestion(selected: String, name: String) {
        #expect(QuestionNaming.kindName(for: selected) == name)
    }

    @Test("words with no recognised kind have no kind name", arguments: ["Dana", "thanks for the call", ""])
    func whenSelectionIsWords_thenNoKindName(selected: String) {
        #expect(QuestionNaming.kindName(for: selected) == nil)
    }

    @Test("a taken name gets the next free number")
    func whenNameTaken_thenNumbered() {
        #expect(QuestionNaming.unique("date", among: []) == "date")
        #expect(QuestionNaming.unique("date", among: ["date"]) == "date 2")
        #expect(QuestionNaming.unique("date", among: ["date", "date 2"]) == "date 3")
    }

    @Test("the model is asked about the blank in its text, with what it says now")
    func whenAsked_thenTheBlankStandsInItsText() {
        let text = "Hi Dana, your order ships today"
        let ask = QuestionNaming.request(in: text, selection: (text as NSString).range(of: "Dana"))

        #expect(ask.message.contains("Hi [blank], your order ships today"))
        #expect(ask.message.contains("Dana"))
    }

    @Test("only a short, plain answer names a question")
    func whenModelAnswers_thenOnlyAUsableNameIsTaken() {
        #expect(QuestionNaming.name(fromAnswer: "1. Customer name.\n") == "Customer name")
        #expect(QuestionNaming.name(fromAnswer: "\"first name\"") == "first name")
        #expect(QuestionNaming.name(fromAnswer: "a {{name}}") == nil)
        #expect(QuestionNaming.name(fromAnswer: "") == nil)
        #expect(QuestionNaming.name(fromAnswer: "one two three four five six") == nil)
    }
}
