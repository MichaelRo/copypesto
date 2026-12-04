// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

struct MobileTheme: Equatable {
    let accentHex: String
    let groundHex: String
    /// The dark card's opaque fill, or nil in light, where a card is white.
    let cardHex: String?

    static func resolve(accent stored: String, theme: String, darkTheme: String, isDark: Bool) -> MobileTheme {
        let colors = WidgetSnapshot.Theme.colors(accent: stored, theme: theme, darkTheme: darkTheme, isDark: isDark)
        let card = isDark ? AppTheme.cardHex(onDarkGround: colors.ground) : nil
        return MobileTheme(accentHex: colors.accent, groundHex: colors.ground, cardHex: card)
    }
}
