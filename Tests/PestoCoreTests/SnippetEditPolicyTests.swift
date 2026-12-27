// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore

@Suite("How the clip editor treats a snippet's text (ADR 0016)")
struct SnippetEditPolicyTests {
    private func range(of part: String, in text: String) -> NSRange {
        (text as NSString).range(of: part)
    }

    @Test("a selection keeps its words as the default; without the model's name the question is named for its kind")
    func whenSelectionMadeAQuestion_thenItIsATokenWithItsNameSelected() throws {
        let text = "Hi Dana, thanks"
        let made = try #require(SnippetEditPolicy.makingQuestion(
            in: text, selection: range(of: "Dana", in: text), fallbackName: "question"
        ))

        #expect(made.text == #"Hi {{input:question default="Dana"}}, thanks"#)
        #expect((made.text as NSString).substring(with: made.nameRange) == "question")
    }

    @Test("a recognised kind names the question when the model gave no name")
    func whenSelectionIsADate_thenTheQuestionIsNamedDate() throws {
        let text = "Due 2026-12-10, thanks"
        let made = try #require(SnippetEditPolicy.makingQuestion(
            in: text, selection: range(of: "2026-12-10", in: text), fallbackName: "question"
        ))

        #expect(FillInParser.fields(in: made.text).map(\.label) == ["date"])
    }

    @Test("a name already asked in the text gets a number, so two questions never merge into one")
    func whenNameIsTaken_thenItIsNumbered() throws {
        let text = "{{input:question}} and Dana"
        let made = try #require(SnippetEditPolicy.makingQuestion(
            in: text, selection: range(of: "Dana", in: text), fallbackName: "question"
        ))

        #expect(FillInParser.fields(in: made.text).map(\.label) == ["question", "question 2"])
        #expect((made.text as NSString).substring(with: made.nameRange) == "question 2")
    }

    @Test("a name from the on-device model names the question; the selected words stay its default")
    func whenNameGiven_thenTheQuestionTakesIt() throws {
        let text = "Order 48213 ships"
        let made = try #require(SnippetEditPolicy.makingQuestion(
            in: text, selection: range(of: "48213", in: text), name: "order number"
        ))

        #expect(made.text == #"Order {{input:order number default="48213"}} ships"#)
        #expect((made.text as NSString).substring(with: made.nameRange) == "order number")
    }

    @Test("with nothing selected, a question with the given name goes in at the caret")
    func whenNothingSelected_thenTheNamedQuestionIsInserted() throws {
        let text = "Hello "
        let made = try #require(SnippetEditPolicy.makingQuestion(
            in: text, selection: NSRange(location: 6, length: 0), name: "name"
        ))

        #expect(made.text == "Hello {{input:name}}")
        #expect((made.text as NSString).substring(with: made.nameRange) == "name")
    }

    @Test("nothing selected and no name makes nothing")
    func whenNothingSelectedAndNoName_thenNil() {
        #expect(SnippetEditPolicy.makingQuestion(in: "Hello", selection: NSRange(location: 5, length: 0)) == nil)
    }

    @Test("a selection that touches a token is not wrapped again, so tokens never nest")
    func whenSelectionOverlapsAToken_thenNil() {
        let text = "Hi {{input:name}} there"
        #expect(SnippetEditPolicy.makingQuestion(in: text, selection: range(of: "name}} th", in: text)) == nil)
        #expect(SnippetEditPolicy.makingQuestion(in: text, selection: range(of: "{{input", in: text)) == nil)
        #expect(SnippetEditPolicy.makingQuestion(in: text, selection: range(of: "input:na", in: text)) == nil)
        #expect(SnippetEditPolicy.makingQuestion(
            in: text, selection: NSRange(location: 8, length: 0), name: "x"
        ) == nil, "a caret inside a token")
    }

    @Test(
        "a selection across lines gets the plain name and a multi-line question, with no default (a token is one line)"
    )
    func whenSelectionCantNameAQuestion_thenTheFallbackNameIsUsed() throws {
        let text = "line one\nline two"
        let made = try #require(SnippetEditPolicy.makingQuestion(
            in: text, selection: NSRange(location: 0, length: (text as NSString).length), fallbackName: "question"
        ))

        #expect(FillInParser.fields(in: made.text).map(\.label) == ["question"])
        #expect(FillInParser.fields(in: made.text).first?.kind == .text(multiline: true))
        #expect(FillInParser.fields(in: made.text).first?.defaultValue == nil)
    }

    @Test("a default with quotes and backslashes survives the round trip")
    func whenSelectionHoldsQuotes_thenTheDefaultIsEscaped() throws {
        let text = #"Say "hi" \o/ now"#
        let made = try #require(SnippetEditPolicy.makingQuestion(
            in: text, selection: range(of: #""hi" \o/"#, in: text), name: "greeting"
        ))

        #expect(FillInParser.fields(in: made.text).first?.defaultValue == #""hi" \o/"#)
    }

    @Test("what a save did to being a snippet: still, no longer, or became one")
    func whenTextChanges_thenTheSnippetChangeIsNamed() {
        #expect(SnippetEditPolicy.change(from: "Hi {{date}}", to: "Hi {{date}}!") == .stillSnippet)
        #expect(SnippetEditPolicy.change(from: "Hi {{date}}", to: "Hi there") == .noLongerSnippet)
        #expect(SnippetEditPolicy.change(from: "Hi there", to: "Hi {{date}}") == .becameSnippet)
        #expect(SnippetEditPolicy.change(from: "Hi there", to: "Hi you") == .notSnippet)
    }

    @Test("braces become questions before a save, but only while the text has no real token yet")
    func whenPrepared_thenBracesConvertOnlyWithoutATokenYet() {
        #expect(SnippetEditPolicy.prepared("Hi {name}") == "Hi {{input:name}}")
        #expect(SnippetEditPolicy.prepared("Hi {{input:who}} and {json}") == "Hi {{input:who}} and {json}")
        #expect(SnippetEditPolicy.prepared("No braces") == "No braces")
    }

    @Test("the questions section shows only while the text asks something or fills something in")
    func whenTextHasTokens_thenTheQuestionsSectionShows() {
        #expect(SnippetEditPolicy.showsQuestions("Hi {{input:name}}"))
        #expect(SnippetEditPolicy.showsQuestions("Sent {{date}}"))
        #expect(!SnippetEditPolicy.showsQuestions("Plain text"))
        #expect(!SnippetEditPolicy.showsQuestions("Unknown {{whatever this is}}"))
    }

    @Test("inserting a question at the caret after text adds a separating space without doubling existing whitespace")
    func whenCaretAfterNonWhitespace_thenSpaceIsInsertedBeforeToken() throws {
        let afterWord = try #require(SnippetEditPolicy.makingQuestion(
            in: "Hello", selection: NSRange(location: 5, length: 0), name: "name"
        ))
        #expect(afterWord.text == "Hello {{input:name}}")
        #expect((afterWord.text as NSString).substring(with: afterWord.nameRange) == "name")

        let atStart = try #require(SnippetEditPolicy.makingQuestion(
            in: "", selection: NSRange(location: 0, length: 0), name: "name"
        ))
        #expect(atStart.text == "{{input:name}}")
        #expect((atStart.text as NSString).substring(with: atStart.nameRange) == "name")

        let afterNewline = try #require(SnippetEditPolicy.makingQuestion(
            in: "Hello\n", selection: NSRange(location: 6, length: 0), name: "name"
        ))
        #expect(afterNewline.text == "Hello\n{{input:name}}")
        #expect((afterNewline.text as NSString).substring(with: afterNewline.nameRange) == "name")

        let afterEmojiText = "Hello 👋"
        let afterEmoji = try #require(SnippetEditPolicy.makingQuestion(
            in: afterEmojiText, selection: NSRange(location: (afterEmojiText as NSString).length, length: 0),
            name: "name"
        ))
        #expect(afterEmoji.text == "Hello 👋 {{input:name}}")
        #expect((afterEmoji.text as NSString).substring(with: afterEmoji.nameRange) == "name")
    }

    @Test("Return inside a snippet token exits to the end of the token instead of breaking it across lines")
    func whenCaretOrSelectionInsideToken_thenTokenExitLocationMovesAfterClosingBraces() {
        let text = "Hi {{input:name}} there"
        let token = range(of: "{{input:name}}", in: text)
        let name = range(of: "name", in: text)

        #expect(SnippetEditPolicy.tokenExitLocation(for: name, in: text) == NSMaxRange(token))
        #expect(SnippetEditPolicy.tokenExitLocation(
            for: NSRange(location: token.location + 3, length: 0), in: text
        ) == NSMaxRange(token))
        #expect(SnippetEditPolicy.tokenExitLocation(
            for: NSRange(location: NSMaxRange(token), length: 0), in: text
        ) == nil)
        #expect(SnippetEditPolicy.tokenExitLocation(for: NSRange(location: 0, length: 0), in: text) == nil)
        // Selecting the whole document (⌘A) must still let Return replace the selection normally.
        #expect(SnippetEditPolicy.tokenExitLocation(
            for: NSRange(location: 0, length: (text as NSString).length), in: text
        ) == nil)
    }
}
