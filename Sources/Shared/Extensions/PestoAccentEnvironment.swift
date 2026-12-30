// SPDX-License-Identifier: MIT
import SwiftUI

public extension EnvironmentValues {
    /// The user's chosen accent (Pesto green by default). `Color.accentColor` ignores `.tint`, so custom-drawn chrome
    /// (focus rings, chips, selections) reads this instead. Each window's root view sets it.
    @Entry var pestoAccent: Color = .accentColor
    /// The text on a button filled with `pestoAccent` (`PestoProminentButtonStyle`).
    @Entry var pestoAccentLabel: Color = .white
    /// The theme's surface ground color, resolved for the current light or dark appearance.
    @Entry var pestoSurface: Color = .opaqueSurface
    /// A dark card's opaque fill on the theme's solid ground (`AppTheme.cardHex`), or nil where a card keeps its own
    /// recipe: in light (white), on glass, and on the keyboard's own backdrop.
    @Entry var pestoCardFill: Color?
}
