// SPDX-License-Identifier: MIT
import Foundation
import SwiftUI
import Testing
@testable import PestoCore

/// The search page's letters type into Pesto's own field and never into the app (ADR 0063).
@Suite("The keyboard's search page")
@MainActor
struct KeyboardSearchTests {
    @Test("Done with a query keeps its results on the shelf at the normal height, named by the term")
    func whenDoneWithAQuery_thenTheShelfStaysFiltered() {
        let model = KeyboardModel()
        model.openSearch()
        model.typeInSearch("basil ")
        model.finishSearch()

        #expect(!model.isSearching)
        #expect(model.shelfFilter == .words("basil"))
    }

    @Test("Done with an empty query leaves the shelf unfiltered")
    func whenDoneWithNoQuery_thenNoFilterIsKept() {
        let model = KeyboardModel()
        model.openSearch()
        model.typeInSearch("   ")
        model.finishSearch()
        #expect(model.shelfFilter == nil)
    }

    @Test("the term chip reopens the search with the term, and its clear button drops it")
    func whenTermChipUsed_thenSearchReopensOrFilterClears() {
        let model = KeyboardModel()
        model.openSearch()
        model.typeInSearch("gate")
        model.finishSearch()

        model.reopenSearch()
        #expect(model.searchQuery?.text == "gate")
        model.finishSearch()
        #expect(model.shelfFilter == .words("gate"))

        model.clearShelfFilter()
        #expect(model.shelfFilter == nil)
    }

    @Test("hiding the keyboard drops both the open search and a kept filter")
    func whenKeyboardHidden_thenFilterAndSearchAreGone() {
        let model = KeyboardModel()
        model.openSearch()
        model.typeInSearch("gate")
        model.finishSearch()
        model.openSearch()
        model.closeSearch()
        #expect(model.shelfFilter == nil)
        #expect(model.searchQuery == nil)
    }

    @Test("an Ask that found filters closes the page into an asked filter; its chip reopens the question")
    func whenAskFindsFilters_thenTheShelfKeepsTheAskedFilter() {
        let model = KeyboardModel()
        let query = AskPestoQuery(keywords: "address", types: [], range: .week)
        model.openSearch()
        model.typeInSearch("the address I copied last week ")
        model.finishAsk(with: query)

        #expect(!model.isSearching)
        #expect(model.shelfFilter == .asked(question: "the address I copied last week", query: query))
        model.reopenSearch()
        #expect(model.searchQuery?.text == "the address I copied last week")
        #expect(model.shelfFilter == nil)
    }

    @Test("an Ask that found nothing to filter by keeps the plain word search")
    func whenAskFindsNothing_thenTheWordsAreKept() {
        let model = KeyboardModel()
        model.openSearch()
        model.typeInSearch("what was that")
        model.finishAsk(with: AskPestoQuery(keywords: "", types: [], range: .all))
        #expect(model.shelfFilter == .words("what was that"))
    }

    @Test("an answer that arrives after the page closed changes nothing")
    func whenTheAnswerArrivesAfterTheClose_thenNothingIsKept() {
        let model = KeyboardModel()
        model.openSearch()
        model.typeInSearch("links from today")
        model.closeSearch()
        model.finishAsk(with: AskPestoQuery(keywords: "", types: [.url], range: .today))
        #expect(model.shelfFilter == nil)
        #expect(!model.isSearching)
    }

    @Test("the asked chip is named by what was found, the words chip by the words")
    func whenAFilterIsKept_thenItsChipTitleSaysWhatItHolds() {
        let query = AskPestoQuery(keywords: "address", types: [.url], range: .week)
        #expect(KeyboardShelfFilter.asked(question: "q", query: query).title == query.summary)
        #expect(KeyboardShelfFilter.words("gate").title == "gate")
    }

    @Test("the caret shows for half a second from each keystroke, then blinks off and on")
    func whenTimePasses_thenTheCaretBlinksFromTheLastKeystroke() {
        let typed = Date(timeIntervalSinceReferenceDate: 1000)
        #expect(KeyboardSearchCaret.isShown(at: typed, editedAt: typed))
        #expect(KeyboardSearchCaret.isShown(at: typed.addingTimeInterval(0.49), editedAt: typed))
        #expect(!KeyboardSearchCaret.isShown(at: typed.addingTimeInterval(0.5), editedAt: typed))
        #expect(KeyboardSearchCaret.isShown(at: typed.addingTimeInterval(1.1), editedAt: typed))
        #expect(KeyboardSearchCaret.isShown(at: typed.addingTimeInterval(-1), editedAt: typed), "a clock step back")
    }

    @Test("typing, deleting and clearing change only the page's own query, which closing drops")
    func whenTyped_thenOnlyTheQueryChanges() {
        let model = KeyboardModel()
        model.typeInSearch("x")
        #expect(model.searchQuery == nil)
        model.openSearch()
        model.typeInSearch("b")
        model.typeInSearch("asil")
        #expect(model.searchQuery?.search == "basil")
        model.deleteInSearch()
        #expect(model.searchQuery?.text == "basi")
        model.clearSearch()
        #expect(model.searchQuery?.text.isEmpty == true)
        model.closeSearch()
        #expect(model.searchQuery == nil)
        #expect(!model.isSearching)
    }

    @Test("the search page, its keys and the model know nothing of the app's text field")
    func whenScanned_thenTheLettersCannotReachTheApp() throws {
        // SourceTree lives in the regression target; this one reads the four files by name and throws if one moves.
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/MobileKeyboard")
        for name in [
            "KeyboardLetters.swift",
            "KeyboardLetterKey.swift",
            "KeyboardModel.swift",
            "KeyboardSearchPage.swift"
        ] {
            let text = try String(contentsOf: folder.appendingPathComponent(name), encoding: .utf8)
            for forbidden in ["textDocumentProxy", "KeyboardKeys", "insertText", "UIInputViewController"] {
                #expect(!text.contains(forbidden), "\(name) names \(forbidden)")
            }
        }
    }

    @Test("the page offers the layouts of the person's own keyboards, in order, and names those it cannot type")
    func whenResolvingLayouts_thenInputModesLeadAndInputMethodsAreNamed() {
        #expect(
            KeyboardLetters.resolvedLayouts(
                inputModeLanguages: ["emoji", "fr-FR", "he-IL", "dictation", "es-ES"],
                preferredLanguages: ["en-US"]
            ).map(\.id) == ["azerty", "hebrew", "spanish"]
        )
        #expect(
            KeyboardLetters.resolvedLayouts(inputModeLanguages: ["emoji"], preferredLanguages: ["he-IL", "en-US"])
                .map(\.id) == ["hebrew", "qwerty"]
        )
        #expect(KeyboardLetters.inputMethodLanguages(inputModeLanguages: ["en-US", "ja-JP", "zh-Hans"]) == [
            "ja-JP",
            "zh-Hans"
        ])
    }

    @Test("Korean typed on the page joins into syllables, and Delete takes back one jamo")
    func whenKorean_thenTheQueryComposes() {
        let model = KeyboardModel()
        model.openSearch()
        for jamo in ["ㅎ", "ㅏ", "ㄴ"] {
            model.typeInSearch(jamo, composingHangul: true)
        }
        #expect(model.searchQuery?.text == "한")
        model.deleteInSearch(decomposingHangul: true)
        #expect(model.searchQuery?.text == "하")
    }

    @Test("clip card layout direction follows the clip's own script")
    func whenClipHasText_thenCardDirectionMatchesScript() {
        #expect(QuickInsertCardFace.layoutDirection(for: "שלום עולם") == .rightToLeft)
        #expect(QuickInsertCardFace.layoutDirection(for: "مرحبا بالعالم") == .rightToLeft)
        #expect(QuickInsertCardFace.layoutDirection(for: "Basil pesto") == .leftToRight)
        #expect(QuickInsertCardFace.layoutDirection(for: "Привет мир") == .leftToRight)
        #expect(QuickInsertCardFace.layoutDirection(for: "Γεια σου") == .leftToRight)
        #expect(QuickInsertCardFace.layoutDirection(for: "12345") == nil)
    }

    @Test("keyboard interface direction follows preferred UI language, not active RTL input mode")
    func whenPreferredLanguageIsEnglish_thenInterfaceRemainsLTR() {
        #expect(!KeyboardLetters.isInterfaceRTL(preferredLocalizations: ["en"], preferredLanguages: ["en-US"]))
        #expect(KeyboardLetters.isInterfaceRTL(preferredLocalizations: ["he"], preferredLanguages: ["he-IL"]))
        #expect(!KeyboardLetters.isInterfaceRTL(preferredLocalizations: [], preferredLanguages: ["en-US"]))
    }
}
