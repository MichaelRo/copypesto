// SPDX-License-Identifier: MIT
#if canImport(PestoExtensionCore)
import PestoExtensionCore
#else
import PestoCore
#endif
import SwiftUI

/// The theme's ground and accent from the snapshot, and a color clip's swatch with its ink, as the card draws them.
struct WidgetPalette {
    let ground: Color
    let accent: Color
    /// The hairline-bordered card inside a row: white on a light ground, the dark ground lifted one step on a dark one.
    let card: Color
    let isDark: Bool
    /// The theme's accent as hex, the glow of a card whose app gives no color (ADR 0013).
    let accentHex: String

    init(theme: WidgetSnapshot.Theme, isDark: Bool) {
        self.isDark = isDark
        accentHex = theme.accent(dark: isDark)
        ground = Self.color(theme.ground(dark: isDark)) ?? .clear
        accent = Self.color(theme.accent(dark: isDark)) ?? .green
        card = isDark ? Self.color(theme.card(dark: true)) ?? .white.opacity(0.1) : .white
    }

    var hairline: Color {
        .primary.opacity(isDark ? 0.18 : 0.12)
    }

    static func color(_ hex: String) -> Color? {
        HexColorParser.parse(hex).map { Color(.sRGB, red: $0.red, green: $0.green, blue: $0.blue, opacity: 1) }
    }

    func ink(onSwatch hex: String) -> Color {
        guard let fill = HexColorParser.parse(hex) else { return .primary }
        return CardInk.forFill(fill, backdropIsDark: isDark) == .white ? .white : .black
    }
}
