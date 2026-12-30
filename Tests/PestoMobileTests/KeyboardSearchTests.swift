// SPDX-License-Identifier: MIT
import Foundation
import PestoMobileUI
import SwiftUI
import Testing
@testable import PestoCore

/// The search page's letters type into Pesto's own field and never into the app (ADR 0022).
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

    private actor Questions {
        private(set) var asked: [String] = []
        private(set) var models: [Bool] = []

        func note(_ question: String, usesModel: Bool) {
            asked.append(question)
            models.append(usesModel)
        }
    }

    private actor Calls {
        private var count = 0

        func next() -> Int {
            defer { count += 1 }
            return count
        }

        func waitUntil(_ started: Int) async {
            while count < started {
                await Task.yield()
            }
        }
    }

    /// Holds an answer until the test opens it, so an answer that should have been dropped arrives anyway.
    private actor Gate {
        private var isOpen = false
        private var waiting: [CheckedContinuation<Void, Never>] = []

        func wait() async {
            guard !isOpen else { return }
            await withCheckedContinuation { waiting.append($0) }
        }

        func open() {
            isOpen = true
            waiting.forEach { $0.resume() }
            waiting = []
        }
    }

    private func asking(
        _ model: KeyboardModel, answer: AskPestoQuery, gate: Gate? = nil
    )
    -> Questions {
        let questions = Questions()
        model.asker = KeyboardAsk(
            interpret: { question, usesModel in
                await questions.note(question, usesModel: usesModel)
                await gate?.wait()
                return answer
            },
            availability: { .available }
        )
        return questions
    }

    @Test("Ask asks the page's own words, closes into what it found and says so")
    func whenAsked_thenTheAnswerFiltersTheShelf() async {
        let model = KeyboardModel()
        let query = AskPestoQuery(keywords: "address", types: [], range: .week)
        let questions = asking(model, answer: query)
        var spoken: [String] = []
        model.announce = { spoken.append($0) }
        model.openSearch()
        model.typeInSearch("the address I copied last week ")

        let task = model.ask()
        #expect(model.isAsking)
        await task?.value

        #expect(await questions.asked == ["the address I copied last week"])
        #expect(!model.isAsking)
        #expect(model.shelfFilter == .asked(question: "the address I copied last week", query: query))
        #expect(spoken == [String(localized: "Filters applied: \(query.summary)")])
    }

    @Test("an answer with nothing to filter by keeps the word search, and says so")
    func whenTheAnswerHasNoFilters_thenTheWordsAreKeptAndSaid() async {
        let model = KeyboardModel()
        _ = asking(model, answer: AskPestoQuery(keywords: "", types: [], range: .all))
        var spoken: [String] = []
        model.announce = { spoken.append($0) }
        model.openSearch()
        model.typeInSearch("what was that")

        await model.ask()?.value

        #expect(model.shelfFilter == .words("what was that"))
        #expect(spoken == [String(localized: "No filters found in that. Showing matches for the words.")])
    }

    @Test("Ask may use the model only when the set carries the switch on")
    func whenAsked_thenTheSetsSwitchDecidesTheModel() async {
        for isOn in [true, false] {
            let model = KeyboardModel()
            model.menu = KeyboardMenu(hasFullAccess: true) {
                QuickInsertSet(createdAt: .now, entries: [], asksWithModel: isOn)
            }
            let questions = asking(model, answer: AskPestoQuery(keywords: "tea", types: [], range: .all))
            model.openSearch()
            model.typeInSearch("tea")
            await model.ask()?.value
            #expect(await questions.models == [isOn])
        }
    }

    @Test("a blank field asks nothing")
    func whenTheFieldIsBlank_thenNothingIsAsked() async {
        let model = KeyboardModel()
        let questions = asking(model, answer: AskPestoQuery(keywords: "x", types: [], range: .all))
        model.openSearch()
        model.typeInSearch("   ")
        #expect(model.ask() == nil)
        #expect(!model.isAsking)
        #expect(await questions.asked.isEmpty)
    }

    @Test("an edit, Done, reopening or closing while Ask runs drops its answer")
    func whenThePageChangesWhileAsking_thenTheAnswerIsDropped() async {
        let query = AskPestoQuery(keywords: "", types: [.url], range: .today)
        struct Change {
            let name: String
            let act: (KeyboardModel) -> Void
            var kept: KeyboardShelfFilter?
        }
        let changes = [
            Change(name: "typing") { $0.typeInSearch("s") },
            Change(name: "deleting") { $0.deleteInSearch() },
            Change(name: "clearing") { $0.clearSearch() },
            Change(name: "Done", act: { $0.finishSearch() }, kept: .words("links from today")),
            Change(name: "closing, a pick or hiding") { $0.closeSearch() },
            Change(name: "opening again") { $0.openSearch() }
        ]
        for change in changes {
            let (name, act, kept) = (change.name, change.act, change.kept)
            let model = KeyboardModel()
            var spoken: [String] = []
            model.announce = { spoken.append($0) }
            let gate = Gate()
            _ = asking(model, answer: query, gate: gate)
            model.openSearch()
            model.typeInSearch("links from today")
            let task = model.ask()
            act(model)
            #expect(!model.isAsking, "\(name)")
            await gate.open()
            await task?.value
            #expect(model.shelfFilter == kept, "\(name)")
            #expect(spoken.isEmpty, "\(name)")
        }
    }

    @Test("a second Ask replaces the first, whose answer never applies")
    func whenAskedAgain_thenOnlyTheLastAnswerApplies() async {
        let model = KeyboardModel()
        let calls = Calls()
        let gate = Gate()
        model.asker = KeyboardAsk { _, _ in
            guard await calls.next() == 0 else {
                return AskPestoQuery(keywords: "", types: [.image], range: .week)
            }
            await gate.wait()
            return AskPestoQuery(keywords: "", types: [.url], range: .today)
        }
        model.openSearch()
        model.typeInSearch("pictures this week")
        let first = model.ask()
        await calls.waitUntil(1)
        let second = model.ask()
        await second?.value
        await gate.open()
        await first?.value
        #expect(model.shelfFilter == .asked(
            question: "pictures this week", query: AskPestoQuery(keywords: "", types: [.image], range: .week)
        ))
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

    @Test("Ask is fed only the page's own query: no other text reaches the interpreter (ADR 0022)")
    func whenScanned_thenAskReadsOnlyTheQuery() throws {
        let folder = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/MobileKeyboard")
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" }
        #expect(files.count > 20, "the keyboard's sources moved")
        var asks: [String] = []
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
            for forbidden in ["QueryInterpreter", "interpret("] {
                #expect(!text.contains(forbidden), "\(file.lastPathComponent) names \(forbidden)")
            }
            for line in text.split(separator: "\n") where line.contains(".ask(") && !line.contains(".ask()") {
                asks.append("\(file.lastPathComponent): \(line.trimmingCharacters(in: .whitespaces))")
            }
        }
        #expect(asks.count == 1 && asks[0].hasPrefix("KeyboardModel.swift: ") && asks[0].contains(".ask(question, "))
        let model = try String(contentsOf: folder.appendingPathComponent("KeyboardModel.swift"), encoding: .utf8)
        #expect(model.contains("guard let question = searchQuery?.search"))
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

    @Test("search action key shows a magnifying glass when text is entered and Done only when empty")
    func whenQueryChanges_thenSearchGlyphFollowsNonEmptyText() {
        #expect(!KeyboardSearchPage.showsSearchGlyph(for: ""))
        #expect(!KeyboardSearchPage.showsSearchGlyph(for: "   "))
        #expect(KeyboardSearchPage.showsSearchGlyph(for: "basil"))
    }
}
