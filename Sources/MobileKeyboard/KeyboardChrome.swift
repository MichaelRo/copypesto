// SPDX-License-Identifier: MIT
import PestoMobileUI
import SwiftUI

/// Shared visual tokens for `PestoKeyboard` so the main shelf, search page, and snippet fill page share one native
/// translucent chrome with a subtle Pesto theme tint (falling back to the solid theme ground under Reduce
/// Transparency).
enum KeyboardChrome {
    static func backdrop(surface: Color, dark: Bool, reduceTransparency: Bool) -> Color {
        if reduceTransparency { return surface }
        return surface.opacity(dark ? 0.34 : 0.42)
    }

    static func fieldFill(dark: Bool, reduceTransparency: Bool) -> Color {
        if reduceTransparency {
            return Color(uiColor: dark ? .secondarySystemBackground : .systemBackground)
        }
        return dark ? Color.white.opacity(0.18) : Color.white.opacity(0.88)
    }

    static func fieldBorder(accent: Color, dark: Bool) -> Color {
        accent.opacity(dark ? 0.45 : 0.38)
    }

    static func keyShadow(dark: Bool) -> Color {
        Color.black.opacity(dark ? 0.6 : 0.35)
    }
}
