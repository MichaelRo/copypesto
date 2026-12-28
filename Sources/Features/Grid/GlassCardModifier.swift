// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

// MARK: - Glass card background modifier

/// Cards are content, not chrome: a plain surface with an adaptive border. Liquid Glass is reserved for the shelf.
struct GlassCardModifier: ViewModifier {
    @Environment(\.pestoAccent) var accent
    let isSelected: Bool
    let isFocused: Bool
    let isHovered: Bool
    let isLifted: Bool
    var isSuggested: Bool = false
    let cornerRadius: CGFloat
    /// The source app's color at the card's foot (ADR 0013); `showsGlow` is false on a picture, a color or a covered
    /// card.
    var glowColorHex: String?
    var showsGlow = false
    /// The wash of a mark's color over a text card's fill (ADR 0015); nil when the card takes none.
    var markTint: Color?
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.shelfDrawsGlass) private var shelfDrawsGlass
    @AppStorage(Setting.appTheme) private var themeRaw: String
    @AppStorage(Setting.appThemeDark) private var darkThemeRaw: String

    private var glow: CardGlow? {
        guard showsGlow else { return nil }
        let isDark = colorScheme == .dark
        let theme = AppTheme.resolve(light: themeRaw, dark: darkThemeRaw, isDark: isDark)
        return CardGlow.decide(
            colorHex: glowColorHex, themeAccentHex: theme.accentHex(dark: isDark), isDark: isDark,
            isGlass: shelfDrawsGlass ?? false, increaseContrast: contrast == .increased, isSelected: isSelected
        )
    }

    @Environment(\.colorSchemeContrast) private var contrast

    private var borderColor: Color {
        if isSelected || isFocused || isSuggested { return accent }
        let base = contrast == .increased ? 0.45 : 0.14
        return Color.primary.opacity(isHovered ? base * 1.6 : base)
    }

    private var lineWidth: CGFloat {
        if isSuggested { return 2.0 }
        if isSelected || isFocused { return 1.5 }
        return 0.75
    }

    func body(content: Content) -> some View {
        content
            .background {
                // The shadow belongs to this fill alone: cast by the whole card it re-blurred the text and pictures
                // on top of it each frame.
                RoundedRectangle(cornerRadius: cornerRadius).adaptiveCardFill()
                    .overlay {
                        if let markTint {
                            RoundedRectangle(cornerRadius: cornerRadius).fill(markTint)
                        }
                    }
                    .overlay { CardGlowView(glow: glow).clipShape(RoundedRectangle(cornerRadius: cornerRadius)) }
                    .shadow(
                        color: .black.opacity(isLifted ? 0.28 : 0.10),
                        radius: isLifted ? 14 : 4,
                        y: isLifted ? 8 : 2
                    )
                if isSelected {
                    RoundedRectangle(cornerRadius: cornerRadius).fill(accent.opacity(0.14))
                }
            }
            .overlay {
                ZStack {
                    if colorScheme == .dark {
                        RoundedRectangle(cornerRadius: cornerRadius)
                            .strokeBorder(
                                LinearGradient(
                                    colors: [Color.white.opacity(0.10), Color.white.opacity(0)],
                                    startPoint: .top,
                                    endPoint: .center
                                ),
                                lineWidth: 0.5
                            )
                            .opacity(isSelected || isFocused || isSuggested ? 0 : 1)
                    }
                    RoundedRectangle(cornerRadius: cornerRadius)
                        .strokeBorder(borderColor, lineWidth: lineWidth)
                }
            }
    }
}
