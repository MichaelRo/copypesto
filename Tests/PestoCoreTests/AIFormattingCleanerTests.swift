// SPDX-License-Identifier: MIT
import Testing
@testable import PestoCore

@Suite("Clean AI Formatting")
struct AIFormattingCleanerTests {
    @Test("typographic punctuation becomes plain ASCII", arguments: [
        ("\u{201C}Quoted\u{201D} and \u{201E}low\u{201F}", "\"Quoted\" and \"low\""),
        ("It\u{2019}s \u{2018}fine\u{2019}", "It's 'fine'"),
        ("Wait\u{2026}", "Wait..."),
        ("a\u{2014}b", "a - b"),
        ("a \u{2014} b", "a - b"),
        ("a  \u{2014}  b", "a - b"),
        ("\u{2014} first item", "- first item"),
        ("one\n\u{2014}two", "one\n- two"),
        ("pages 10\u{2013}12", "pages 10-12"),
        ("Paris \u{2013} London", "Paris - London"),
        ("a\u{2015}b", "a - b"),
        ("word\u{2014}\nnext", "word -\nnext")
    ])
    func whenTypographic_thenASCII(input: String, expected: String) {
        #expect(AIFormattingCleaner.cleaned(input) == expected)
    }

    @Test("odd spaces become plain spaces")
    func whenNonBreakingSpaces_thenSpaces() {
        #expect(AIFormattingCleaner.cleaned("a\u{00A0}b\u{202F}c\u{2009}d\u{2007}e") == "a b c d e")
    }

    @Test("invisible characters are removed")
    func whenZeroWidth_thenRemoved() {
        #expect(AIFormattingCleaner.cleaned("\u{FEFF}he\u{200B}llo\u{2060} wo\u{00AD}rld") == "hello world")
        #expect(AIFormattingCleaner.cleaned("ab\u{200D}cd\u{200C}ef") == "abcdef")
    }

    @Test("joiners that build an emoji or a word in another script are kept")
    func whenJoinerIsMeaningful_thenKept() {
        let family = "\u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467}"
        #expect(AIFormattingCleaner.cleaned("Hi \(family)") == "Hi \(family)")
        let persian = "\u{0645}\u{06CC}\u{200C}\u{062E}\u{0648}\u{0627}\u{0647}\u{0645}"
        #expect(AIFormattingCleaner.cleaned(persian) == persian)
        let hebrew = "\u{05E9}\u{05DC}\u{05D5}\u{05DD}\u{200F} 123"
        #expect(AIFormattingCleaner.cleaned(hebrew) == hebrew)
    }

    @Test("plain text is unchanged and cleaning twice changes nothing more")
    func whenCleanedTwice_thenSame() {
        #expect(AIFormattingCleaner.cleaned("plain - text 'ok' \"yes\"...") == "plain - text 'ok' \"yes\"...")
        let messy = "\u{201C}A\u{201D}\u{2014}b\u{2026} \u{2014} c\u{00A0}d\u{200B}"
        let once = AIFormattingCleaner.cleaned(messy)
        #expect(AIFormattingCleaner.cleaned(once) == once)
    }

    @Test("the transform runs the cleaner and is offered for text and code")
    func whenTransform_thenOffered() {
        #expect(TextTransform.cleanAIFormatting.apply(to: "It\u{2019}s") == "It's")
        #expect(TextTransform.available(for: .text).contains(.cleanAIFormatting))
        #expect(TextTransform.available(for: .code).contains(.cleanAIFormatting))
        #expect(!TextTransform.available(for: .url).contains(.cleanAIFormatting))
    }
}
