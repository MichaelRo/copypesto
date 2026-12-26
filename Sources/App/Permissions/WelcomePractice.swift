// SPDX-License-Identifier: MIT
import Observation

/// The welcome's practice field. Pesto never pastes into its own windows (`FocusRestoration.capture`), so while this
/// page is in front the paste flow hands the clip here (`AppDelegate.practicePaste`).
@MainActor
@Observable
final class WelcomePractice {
    private(set) var isShowing = false
    private(set) var hasCopied = false
    private(set) var hasLanded = false
    /// A picture or a file landed: the field holds text only, so it says so.
    private(set) var landedWithoutText = false
    private(set) var focusRequest = 0
    var text = ""

    func appear() {
        isShowing = true
        requestFocus()
    }

    func disappear() {
        isShowing = false
    }

    func noteCopied() {
        hasCopied = true
        requestFocus()
    }

    func requestFocus() {
        focusRequest += 1
    }

    /// `clip` is nil for a clip with no text.
    func land(_ clip: String?) {
        guard isShowing else { return }
        if let clip { text = clip }
        landedWithoutText = clip == nil
        hasLanded = true
        requestFocus()
    }
}
