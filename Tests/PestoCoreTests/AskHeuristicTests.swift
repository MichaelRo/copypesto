// SPDX-License-Identifier: MIT
import Testing
@testable import PestoCore

@Suite("AskHeuristic")
struct AskHeuristicTests {
    @Test("one word, or two plain words, is a search for those words")
    func whenShort_thenNotAQuestion() {
        #expect(!AskHeuristic.looksLikeQuestion(""))
        #expect(!AskHeuristic.looksLikeQuestion("Quarterly"))
        #expect(!AskHeuristic.looksLikeQuestion("meeting notes"))
    }

    @Test("a question mark makes it a question, whatever its length")
    func whenQuestionMark_thenQuestion() {
        #expect(AskHeuristic.looksLikeQuestion("invoice?"))
    }

    @Test("a question or command word, or a time or type word, with another word makes it a question")
    func whenIntentWord_thenQuestion() {
        #expect(AskHeuristic.looksLikeQuestion("find invoice"))
        #expect(AskHeuristic.looksLikeQuestion("images today"))
        #expect(AskHeuristic.looksLikeQuestion("slack links"))
        #expect(AskHeuristic.looksLikeQuestion("yesterday meeting"))
    }

    @Test("three words or more read as a sentence in any language")
    func whenThreeWords_thenQuestion() {
        #expect(AskHeuristic.looksLikeQuestion("images from today"))
        #expect(AskHeuristic.looksLikeQuestion("quarterly report draft"))
        #expect(AskHeuristic.looksLikeQuestion("תמונות מהשבוע האחרון"))
        #expect(AskHeuristic.looksLikeQuestion("imágenes de ayer"))
    }

    @Test("a multi-word query in any language that has no results is asked when Return finds nothing")
    func whenNoResults_thenReturnAsks() {
        #expect(AskHeuristic.returnAsks(text: "links from slack last week", resultCount: 0))
        #expect(AskHeuristic.returnAsks(text: "תמונות היום", resultCount: 0))
        #expect(AskHeuristic.returnAsks(text: "imágenes ayer", resultCount: 0))
        #expect(!AskHeuristic.returnAsks(text: "links from slack last week", resultCount: 4))
        #expect(!AskHeuristic.returnAsks(text: "xyz", resultCount: 0))
        #expect(!AskHeuristic.returnAsks(text: "@code today", resultCount: 0))
    }

    @Test("Ask is offered for any typed text, and put away once it has applied what the field holds")
    func whenTextTyped_thenAskOfferedUntilApplied() {
        #expect(!AskHeuristic.offersAsk(text: "  ", lastAppliedKeywords: nil))
        #expect(AskHeuristic.offersAsk(text: "invoice", lastAppliedKeywords: nil))
        #expect(!AskHeuristic.offersAsk(text: "slack ", lastAppliedKeywords: "slack"))
        #expect(AskHeuristic.offersAsk(text: "slack links", lastAppliedKeywords: "slack"))
    }
}
