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
    var keyboardSize: KeyboardSize = .medium
    var showsExpandedPage: Bool {
        isSearching || isFillingSnippet
    }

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

    var isSearching: Bool {
        searchQuery != nil
    }

    func openSearch(starting text: String? = nil, limit: Int = KeyboardQuery.maxLength) {
        searchQuery = KeyboardQuery(starting: text, limit: limit)
    }

    func closeSearch() {
        searchQuery = nil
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
