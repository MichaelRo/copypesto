// SPDX-License-Identifier: MIT
import Foundation
import PestoExtensionCore
import PestoMobileUI

/// What a key does to the field being typed in, set by the view controller that owns the text document proxy.
@MainActor
struct KeyboardKeys {
    let insert: (String) -> Void
    let deleteBackward: () -> Void
    let switchKeyboard: () -> Void
    /// Sets the keyboard's height again, after the search page opens or closes.
    let relayout: () -> Void
    /// Updates the card size directly from inside the keyboard and persists it for Settings.
    var setKeyboardSize: ((KeyboardSize) -> Void)?
    /// Opens a `pesto://` link in the host app (only works when Full Access is granted).
    var openURL: ((URL) -> Void)?
    /// Saves the text the person selected in the app as a clip (ADR 0022).
    var saveSelection: ((String) -> Void)?
    var adjustCaret: ((Int) -> Void)?
    var documentID: (() -> UUID)?
    /// Called when a clip tap discovers the set's History Lock deadline has passed (ADR 0022).
    var didExpireLock: (() -> Void)?
}
