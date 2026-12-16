// SPDX-License-Identifier: MIT
import UIKit

enum PestoKeyboardPresence {
    /// Whether Pesto's keyboard is among the person's keyboards. UIKit names no public way to ask; an input mode's
    /// `identifier` is read by key-value coding, in this one place so a change in iOS needs one fix.
    @MainActor
    static var isAdded: Bool {
        UITextInputMode.activeInputModes.contains { mode in
            (mode.value(forKey: "identifier") as? String)?.contains("net.copypesto.pesto") == true
        }
    }
}
