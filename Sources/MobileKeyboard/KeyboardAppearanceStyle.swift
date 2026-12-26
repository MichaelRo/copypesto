// SPDX-License-Identifier: MIT
import UIKit

/// Which of dark and light Pesto's keys, cards and search page are drawn in. iOS draws the ground behind them, and its
/// own Globe row, in the inherited trait: the text field's own request when it made one, the app's or the phone's style
/// otherwise. `keyboardAppearance` is not that answer. iOS turns a field's "default" into dark or light when the field
/// gets the keyboard, and leaves it there when the phone changes at sunset.
struct KeyboardAppearanceStyle {
    private var lastSystemStyle: Bool?

    static func style(for appearance: UIKeyboardAppearance?) -> UIUserInterfaceStyle {
        switch appearance {
        case .dark: .dark
        case .light: .light
        default: .unspecified
        }
    }

    static func style(isDark: Bool?) -> UIUserInterfaceStyle {
        isDark.map { $0 ? .dark : .light } ?? .unspecified
    }

    /// Until the keyboard is on screen the inherited trait is still the one from before the request, so the request
    /// decides and the keyboard doesn't slide in with the wrong colors.
    mutating func resolve(
        requested: UIKeyboardAppearance?, screen: UIUserInterfaceStyle?, inherited: UIUserInterfaceStyle, isShown: Bool
    )
    -> Bool? {
        let ground = Self.isDark(requested: nil, system: inherited)
        // UIScreen ignores an app's own style and reports a stale light mode across app switches.
        if let system = ground ?? Self.isDark(requested: nil, system: screen) { lastSystemStyle = system }
        if isShown, let ground { return ground }
        return Self.isDark(requested: requested, system: nil) ?? lastSystemStyle
    }

    mutating func reset() {
        lastSystemStyle = nil
    }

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
