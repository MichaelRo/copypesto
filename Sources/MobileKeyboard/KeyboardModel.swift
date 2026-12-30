// SPDX-License-Identifier: MIT
import CoreGraphics
import Observation
import PestoExtensionCore
import PestoMobileUI
import UIKit

/// What the keyboard's view draws: the menu, the text selected in the app (ADR 0022), the search page's own query
/// (ADR 0022) and whether iOS wants the keyboard's own switch key.
@MainActor
@Observable
final class KeyboardModel {
    var menu = KeyboardMenu(hasFullAccess: false) { nil } {
        didSet { menuRevision &+= 1 }
    }

    var menuRevision: UInt64 = 0
    var isLoadingClips = false
    var isFillingSnippet = false
    var keyboardSize: KeyboardSize = .system
    var loadingTheme: WidgetSnapshot.Theme = .brand
    var appearanceIsDark: Bool?
    /// Bumped whenever the app notifies the keyboard that quick-insert media sidecars updated.
    var mediaReloadRevision: UInt64 = 0
    /// Bumped once when off-main thumbnail predecoding completes so image cards display cached frames without
    /// cancelling GIF decodes or invalidating text/code/link cards (K2).
    var thumbnailPredecodeRevision: UInt64 = 0
    #if DEBUG || PESTO_TEST_HOOKS
    /// Test-only chip switch trigger driving the exact same `@State chip` transition as tapping a `KeyboardChip`.
    var benchSelectedChip: KeyboardMenu.Chip?
    #endif

    var showsGlobeKey = true
    /// What became of the last save, shown in the chip row for a moment.
    var captureNotice: KeyboardCaptureNotice?
    /// The text selected in the app, which the Save Selection chip saves (ADR 0022).
    var selection: String?
    /// The search page's query while it is open, nil when it is closed. Its letter keys change only this: the model
    /// has no way to reach the app's text field.
    private(set) var searchQuery: KeyboardQuery?

    /// The search Done or Ask left on the shelf (ADR 0022): the shelf shows its matches under a term chip
    /// until the chip's clear button, another chip or the keyboard hiding drops it.
    private(set) var shelfFilter: KeyboardShelfFilter?

    /// The one question in flight (ADR 0022); a test hands in one with its own interpreter.
    var asker = KeyboardAsk()

    @ObservationIgnored var announce: @MainActor (String) -> Void = {
        UIAccessibility.post(notification: .announcement, argument: $0)
    }

    /// The Ask signpost (ADR 0022), from the tap until the answer applies or something drops it; it carries no text.
    @ObservationIgnored private var asking: PerfInterval?

    var isSearching: Bool {
        searchQuery != nil
    }

    func openSearch(starting text: String? = nil, limit: Int = KeyboardQuery.maxLength) {
        cancelAsk()
        searchQuery = KeyboardQuery(starting: text, limit: limit)
    }

    /// Leaves the page and anything it left on the shelf: a clip picked from the page, or the keyboard hiding.
    /// Keeps the lazily warmed `KeyboardSearchIndex` alive across search toggles until memory warning, lock, or
    /// keyboard dismiss (K3).
    func closeSearch() {
        cancelAsk()
        searchQuery = nil
        shelfFilter = nil
    }

    /// Done: a query keeps its results on the shelf, an empty one leaves the shelf as it was before.
    func finishSearch() {
        cancelAsk()
        if let words = searchQuery?.search {
            shelfFilter = .words(words)
        }
        searchQuery = nil
    }

    /// Transitions the keyboard model into the locked state when the set's grace window has elapsed (ADR 0022).
    @discardableResult
    func lockIfExpired(at now: Date = .now) -> Bool {
        guard menu.isLockedAt(now) else { return false }
        if menu.state != .locked {
            let lockedSet = QuickInsertSet.locked(accent: menu.accent, keyboardSize: menu.keyboardSize)
            menu = KeyboardMenu(hasFullAccess: true, now: now) { lockedSet }
        }
        closeSearch()
        menu.clearSearchIndex()
        isFillingSnippet = false
        return true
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

    /// The Ask control: the page's own words, and nothing else, become the question (ADR 0022). Its answer closes the
    /// page through `finishAsk`; an edit, Done, a close or a second Ask drops it first. The task is for a test to
    /// await.
    @discardableResult
    func ask() -> Task<Void, Never>? {
        guard let question = searchQuery?.search else { return nil }
        endAskInterval()
        asking = PerfSignposts.ask.begin("Ask")
        let task = asker.ask(question, asksWithModel: menu.asksWithModel) { [weak self] query in
            guard let self, searchQuery != nil else { return }
            endAskInterval()
            finishAsk(with: query)
            if case .asked = shelfFilter {
                announce(String(localized: "Filters applied: \(query.summary)"))
            } else {
                announce(String(localized: "No filters found in that. Showing matches for the words."))
            }
        }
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

    func applySearchAutocomplete(_ hint: SearchTokenHint) {
        cancelAsk()
        let current = searchQuery?.text ?? ""
        let updated = KeyboardTokenAutocomplete.replacingTrailingToken(in: current, with: hint)
        searchQuery = KeyboardQuery(starting: updated, limit: KeyboardQuery.maxLength)
    }

    /// True from the Ask control's tap until its answer applies or something drops it.
    var isAsking: Bool {
        asker.isAsking
    }

    private func cancelAsk() {
        asker.cancel()
        endAskInterval()
    }

    private func endAskInterval() {
        asking?.end()
        asking = nil
    }
}

extension KeyboardModel {
    /// The one place the keyboard's height is decided: the chosen size, taller only for the snippet fill page. The
    /// search page keeps the shelf's height (ADR 0022), which `KeyboardSearchMetricsTests` pins through this.
    func keyboardHeight(isRegular: Bool, isLandscape: Bool) -> CGFloat {
        KeyboardLayout.totalHeight(
            size: keyboardSize, isRegular: isRegular, isLandscape: isLandscape, isFillingSnippet: isFillingSnippet
        )
    }
}
