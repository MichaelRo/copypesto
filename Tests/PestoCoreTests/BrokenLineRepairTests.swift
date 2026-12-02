// SPDX-License-Identifier: MIT
import Testing
@testable import PestoCore

@Suite("Fix Broken Lines")
struct BrokenLineRepairTests {
    @Test("lines broken inside a paragraph are joined", arguments: [
        ("The quick brown\nfox jumps over\nthe lazy dog.", "The quick brown fox jumps over the lazy dog."),
        ("trailing   \n  spaces from OCR  ", "trailing spaces from OCR"),
        ("windows\r\nline\r\nends", "windows line ends"),
        ("old\rmac", "old mac")
    ])
    func whenBrokenParagraph_thenJoined(input: String, expected: String) {
        #expect(BrokenLineRepair.repaired(input) == expected)
    }

    @Test("blank lines keep paragraphs apart")
    func whenParagraphs_thenKept() {
        let input = "First para\ngoes on.\n\n  \nSecond para\nhere."
        #expect(BrokenLineRepair.repaired(input) == "First para goes on.\n\nSecond para here.")
    }

    @Test("a word hyphenated at the end of a line is mended")
    func whenHyphenatedWord_thenMended() {
        #expect(BrokenLineRepair.repaired("an exam-\nple of hyphen-\nation") == "an example of hyphenation")
        #expect(BrokenLineRepair.repaired("Jean-\nPaul Sartre") == "Jean-Paul Sartre")
        #expect(BrokenLineRepair.repaired("pages 10-\n12") == "pages 10-12")
        #expect(BrokenLineRepair.repaired("a list -\nnot a word") == "a list - not a word")
    }

    @Test("list items stay on their own lines")
    func whenList_thenItemsKept() {
        let input = "Shopping:\n- milk\n- eggs that are\nfree range\n* bread\n• jam\n1. one\n2) two"
        let expected = "Shopping:\n- milk\n- eggs that are free range\n* bread\n• jam\n1. one\n2) two"
        #expect(BrokenLineRepair.repaired(input) == expected)
    }

    @Test("repairing twice changes nothing more")
    func whenRepairedTwice_thenSame() {
        let once = BrokenLineRepair.repaired("a\nb-\nc\n\n- x\ny")
        #expect(BrokenLineRepair.repaired(once) == once)
    }

    @Test("the transform is offered for text, not for code")
    func whenTransform_thenOfferedForTextOnly() {
        #expect(TextTransform.fixBrokenLines.apply(to: "a\nb") == "a b")
        #expect(TextTransform.available(for: .text).contains(.fixBrokenLines))
        #expect(!TextTransform.available(for: .code).contains(.fixBrokenLines))
    }
}
