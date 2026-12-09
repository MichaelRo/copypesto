// SPDX-License-Identifier: MIT
import CoreGraphics
import Observation
import PestoCore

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
    /// A copy made while the keyboard is open waits for Apple's Paste button (ADR 0104).
    var copyWaiting = false
    var captureNotice: KeyboardCaptureNotice?
    /// The text selected in the app, which the Save Selection chip saves (ADR 0105).
    var selection: String?
    /// The search page's query while it is open, nil when it is closed. Its letter keys change only this: the model
    /// has no way to reach the app's text field.
    private(set) var searchQuery: KeyboardQuery?

    /// The search Done or Ask left on the shelf (ADRs 0112, 0116): the shelf shows its matches under a term chip
    /// until the chip's clear button, another chip or the keyboard hiding drops it.
    private(set) var shelfFilter: KeyboardShelfFilter?

    var isSearching: Bool {
        searchQuery != nil
    }

    func openSearch(starting text: String? = nil, limit: Int = KeyboardQuery.maxLength) {
        searchQuery = KeyboardQuery(starting: text, limit: limit)
    }

    /// Leaves the page and anything it left on the shelf: a clip picked from the page, or the keyboard hiding.
    func closeSearch() {
        searchQuery = nil
        shelfFilter = nil
    }

    /// Done: a query keeps its results on the shelf, an empty one leaves the shelf as it was before.
    func finishSearch() {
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

    func reopenSearch() {
        openSearch(starting: shelfFilter?.reopensWith)
        shelfFilter = nil
    }

    func clearShelfFilter() {
        shelfFilter = nil
    }

    func typeInSearch(_ characters: String, composingHangul: Bool = false) {
        searchQuery?.type(characters, composingHangul: composingHangul)
    }

    func deleteInSearch(decomposingHangul: Bool = false) {
        searchQuery?.deleteBackward(decomposingHangul: decomposingHangul)
    }

    func clearSearch() {
        searchQuery?.clear()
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
