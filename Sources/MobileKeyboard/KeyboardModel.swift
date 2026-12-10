// SPDX-License-Identifier: MIT
import CoreGraphics
import Observation
import PestoCore
import UIKit

/// What the keyboard's view draws: the menu, the text selected in the app (ADR 0105), the search page's own query
/// (ADR 0063) and whether iOS wants the keyboard's own switch key.
@MainActor
@Observable
final class KeyboardModel {
    var menu = KeyboardMenu(hasFullAccess: false) { nil }
    var isLoadingClips = false
    var isFillingSnippet = false
    var keyboardSize: KeyboardSize = .system
    var appearanceIsDark: Bool?

    var showsGlobeKey = true
    /// What became of the last save, shown in the chip row for a moment.
    var captureNotice: KeyboardCaptureNotice?
    /// The text selected in the app, which the Save Selection chip saves (ADR 0105).
    var selection: String?
    /// The search page's query while it is open, nil when it is closed. Its letter keys change only this: the model
    /// has no way to reach the app's text field.
    private(set) var searchQuery: KeyboardQuery?

    /// The search Done or Ask left on the shelf (ADRs 0112, 0116): the shelf shows its matches under a term chip
    /// until the chip's clear button, another chip or the keyboard hiding drops it.
    private(set) var shelfFilter: KeyboardShelfFilter?

    /// True from the Ask control's tap until its answer applies or something drops it (ADR 0116).
    private(set) var isAsking = false
    /// Builds the question's asker from the set's Apple Intelligence switch; a test hands in its own interpreter.
    @ObservationIgnored var makeAsk: @MainActor (_ asksWithModel: Bool) -> KeyboardAsk = {
        KeyboardAsk(asksWithModel: $0)
    }

    @ObservationIgnored var announce: @MainActor (String) -> Void = {
        UIAccessibility.post(notification: .announcement, argument: $0)
    }

    @ObservationIgnored private var asker: KeyboardAsk?
    /// The Ask signpost (ADR 0116), from the tap until the answer applies or something drops it; it carries no text.
    @ObservationIgnored private var asking: PerfInterval?

    var isSearching: Bool {
        searchQuery != nil
    }

    func openSearch(starting text: String? = nil, limit: Int = KeyboardQuery.maxLength) {
        cancelAsk()
        searchQuery = KeyboardQuery(starting: text, limit: limit)
    }

    /// Leaves the page and anything it left on the shelf: a clip picked from the page, or the keyboard hiding.
    func closeSearch() {
        cancelAsk()
        searchQuery = nil
        shelfFilter = nil
    }

    /// Done: a query keeps its results on the shelf, an empty one leaves the shelf as it was before.
    func finishSearch() {
        cancelAsk()
        shelfFilter = searchQuery?.search.map(KeyboardShelfFilter.words)
        searchQuery = nil
    }

    /// Ask's answer closes the page into what it found; one that found nothing keeps the words, and one that comes
    /// back after the page closed is dropped.
    func finishAsk(with query: AskPestoQuery) {
        guard let question = searchQuery?.search else { return }
        shelfFilter = query.hasFilters || !query.keywords.isEmpty
            ? .asked(question: question, query: query)
            : .words(question)
        searchQuery = nil
    }

    /// The Ask control: the page's own words, and nothing else, become the question (ADR 0116). Its answer closes the
    /// page through `finishAsk`; an edit, Done, a close or a second Ask drops it first. The task is for a test to
    /// await.
    @discardableResult
    func ask() -> Task<Void, Never>? {
        guard let question = searchQuery?.search else { return nil }
        cancelAsk()
        let asker = makeAsk(menu.asksWithModel)
        self.asker = asker
        asking = PerfSignposts.ask.begin("Ask")
        let task = asker.ask(question) { [weak self] query in
            guard let self, searchQuery != nil else { return }
            self.asker = nil
            isAsking = false
            endAskInterval()
            finishAsk(with: query)
            if case .asked = shelfFilter {
                announce(String(localized: "Filters applied: \(query.summary)"))
            } else {
                announce(String(localized: "No filters found in that. Showing matches for the words."))
            }
        }
        isAsking = task != nil
        if task == nil { endAskInterval() }
        return task
    }

    func reopenSearch() {
        openSearch(starting: shelfFilter?.reopensWith)
        shelfFilter = nil
    }

    func clearShelfFilter() {
        shelfFilter = nil
    }

    func typeInSearch(_ characters: String, composingHangul: Bool = false) {
        cancelAsk()
        searchQuery?.type(characters, composingHangul: composingHangul)
    }

    func deleteInSearch(decomposingHangul: Bool = false) {
        cancelAsk()
        searchQuery?.deleteBackward(decomposingHangul: decomposingHangul)
    }

    func clearSearch() {
        cancelAsk()
        searchQuery?.clear()
    }

    private func cancelAsk() {
        asker?.cancel()
        asker = nil
        isAsking = false
        endAskInterval()
    }

    private func endAskInterval() {
        asking?.end()
        asking = nil
    }
}

extension KeyboardModel {
    /// The one place the keyboard's height is decided: the chosen size, taller only for the snippet fill page. The
    /// search page keeps the shelf's height (ADR 0114), which `KeyboardSearchMetricsTests` pins through this.
    func keyboardHeight(isRegular: Bool, isLandscape: Bool) -> CGFloat {
        KeyboardLayout.totalHeight(
            size: keyboardSize, isRegular: isRegular, isLandscape: isLandscape, isFillingSnippet: isFillingSnippet
        )
    }
}
