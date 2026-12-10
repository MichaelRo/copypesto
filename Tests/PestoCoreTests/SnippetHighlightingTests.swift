// SPDX-License-Identifier: MIT
import Foundation
import PestoCore
import Testing

@Suite("A snippet's text shows what pasting it asks (ADR 0120)")
struct SnippetHighlightingTests {
    private func spans(_ text: String) -> [(String, SnippetHighlighting.Style)] {
        SnippetHighlighting.spans(in: text).map { ((text as NSString).substring(with: $0.range), $0.style) }
    }

    @Test("a question and a fill are told apart")
    func whenQuestionAndFill_thenEachHasItsStyle() {
        let found = spans("Hi {{input:Name}}, it is {{date}}")
        #expect(found.map(\.0) == ["{{input:Name}}", "{{date}}"])
        #expect(found.map(\.1) == [.question, .fill])
    }

    @Test("an optional section's body is dimmed, and its tags and a token inside it are drawn after it")
    func whenOptionalSection_thenItsBodyComesFirst() {
        let found = spans("A{{optional:PS}} P.S. {{input:Note}}{{/optional}}")
        #expect(found.map(\.0) == [" P.S. {{input:Note}}", "{{optional:PS}}", "{{input:Note}}", "{{/optional}}"])
        #expect(found.map(\.1) == [.optionalBody, .question, .question, .question])
    }

    @Test("plain text and stray braces draw nothing")
    func whenNoToken_thenNoSpans() {
        #expect(SnippetHighlighting.spans(in: "{\"a\": 1} and {name}").isEmpty)
    }
}
