// SPDX-License-Identifier: MIT
import UIKit

/// Apple's keyboard follows the text field's own request (`keyboardAppearance`, a dark keyboard in a dark-themed app
/// while the phone is in Light) and otherwise the system's appearance; Pesto's keys, cards and search page do the same.
enum KeyboardAppearanceStyle {
    static func style(for appearance: UIKeyboardAppearance?) -> UIUserInterfaceStyle {
        switch appearance {
        case .dark: .dark
        case .light: .light
        default: .unspecified
        }
    }

    /// Whether the keyboard draws dark: the field's request, else the phone's own setting. The phone's setting is read
    /// from the screen, never from the keyboard's view: after a field that asked for one look, the view's traits still
    /// carried it when the next field asked for none, and the keyboard stayed light in a dark phone until the field
    /// was tapped again (December 3, note 5).
    static func isDark(requested appearance: UIKeyboardAppearance?, system: UIUserInterfaceStyle?) -> Bool? {
        let resolved = switch style(for: appearance) {
        case .unspecified: system ?? .unspecified
        case let requested: requested
        }
        return switch resolved {
        case .dark: true
        case .light: false
        default: nil
        }
    }
}
