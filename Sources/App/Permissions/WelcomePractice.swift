// SPDX-License-Identifier: MIT
import Observation

/// The welcome's practice field. Pesto never pastes into its own windows (`FocusRestoration.capture`), so while this
/// page is in front the paste flow hands the clip here (`AppDelegate.practicePaste`). Nothing outlives the page: what
/// landed may be a real clip.
@MainActor
@Observable
final class WelcomePractice {
    enum Clip: Equatable {
        case text(String)
        /// A picture or a file: the field holds text only.
        case withoutText
        /// A secret, or any clip while contents are covered: it arrived, and the field does not show it.
        case covered
    }

    private(set) var isShowing = false
    private(set) var hasCopied = false
    /// A clip was picked in the shelf and waits for ⌘V, as it does without the permission.
    private(set) var hasPicked = false
    private(set) var hasLanded = false
    private(set) var received: Clip?
    private(set) var focusRequest = 0
    var text = ""

    func appear(takesKeyboard: Bool = true) {
        isShowing = true
        if takesKeyboard { requestFocus() }
    }

    func disappear() {
        isShowing = false
        hasCopied = false
        startOver()
    }

    /// The permission changed, so the steps did too; or the history locked, or contents are covered.
    func startOver() {
        hasPicked = false
        hasLanded = false
        received = nil
        text = ""
    }

    func noteCopied() {
        hasCopied = true
        requestFocus()
    }

    func requestFocus() {
        focusRequest += 1
    }

    func pick() {
        guard isShowing else { return }
        hasPicked = true
        requestFocus()
    }

    /// A clip picked in the shelf is for this page only when no other app waits for it and no other Pesto window (a
    /// Settings window, an editor) is in front.
    func takesClip(hasTarget: Bool, isInFront: Bool) -> Bool {
        isShowing && isInFront && !hasTarget
    }

    func land(_ clip: Clip) {
        guard isShowing else { return }
        receive(clip)
        hasLanded = true
        requestFocus()
    }

    /// The person's own ⌘V. It finishes the page only after a pick in the shelf: a plain paste shows nothing of Pesto.
    func paste(_ clip: Clip) {
        guard isShowing else { return }
        receive(clip)
        if hasPicked { hasLanded = true }
    }

    private func receive(_ clip: Clip) {
        received = clip
        if case let .text(shown) = clip { text = shown } else { text = "" }
    }
}
