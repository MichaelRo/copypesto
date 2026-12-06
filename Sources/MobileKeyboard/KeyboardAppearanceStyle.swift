// SPDX-License-Identifier: MIT
import UIKit

/// Apple's keyboard follows the text field's own request (`keyboardAppearance`, a dark keyboard in a dark-themed app
/// while the phone is in Light) and otherwise the system's appearance; Pesto's keys, cards and search page do the same.
struct KeyboardAppearanceStyle {
    private var lastSystemStyle: Bool?

    static func style(for appearance: UIKeyboardAppearance?) -> UIUserInterfaceStyle {
        switch appearance {
        case .dark: .dark
        case .light: .light
        default: .unspecified
        }
    }

    mutating func resolve(
        requested: UIKeyboardAppearance?, screen: UIUserInterfaceStyle?, inherited: UIUserInterfaceStyle
    )
    -> Bool? {
        // The view's override can outlast a host field. Keep the last independently observed style across reattachment.
        // Prefer the host-inherited keyboard trait over UIScreen, which ignores app overrideUserInterfaceStyle and
        // reports stale light mode across app switches.
        if let system = Self.isDark(requested: nil, system: inherited)
            ?? Self.isDark(requested: nil, system: screen)
        {
            lastSystemStyle = system
        }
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
