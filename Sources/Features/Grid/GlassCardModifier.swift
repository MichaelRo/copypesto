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
    @Environment(\.pestoResolvedTheme) private var resolvedTheme

    private var glow: CardGlow? {
        guard showsGlow else { return nil }
        let isDark = colorScheme == .dark
        let theme = resolvedTheme ?? AppTheme.resolve(
            light: AppDefaults.store.value(for: Setting.appTheme),
            dark: AppDefaults.store.value(for: Setting.appThemeDark),
            isDark: isDark
        )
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

    /// On a dark Liquid Glass shelf, resting cards have a 10% alpha fill whose 10% shadow contributes ~1% opacity
    /// while forcing an offscreen translucent shadow pass per card per frame; skip it at rest and keep it when lifted.
    private var drawsDropShadow: Bool {
        !(shelfDrawsGlass == true && colorScheme == .dark && !isLifted)
    }

    func body(content: Content) -> some View {
        content
            .background {
                let shape = RoundedRectangle(cornerRadius: cornerRadius)
                // Cast the shadow from the base rounded fill alone — before `markTint` and `CardGlowView` — so the
                // radial gradient and tint wash never become part of the shadow source.
                shape.adaptiveCardFill()
                    .shadow(
                        color: drawsDropShadow ? .black.opacity(isLifted ? 0.28 : 0.10) : .clear,
                        radius: drawsDropShadow ? (isLifted ? 14 : 4) : 0,
                        y: drawsDropShadow ? (isLifted ? 8 : 2) : 0
                    )
                    .overlay {
                        if let markTint { shape.fill(markTint) }
                    }
                    .overlay { CardGlowView(glow: glow).clipShape(shape) }
                if isSelected {
                    shape.fill(accent.opacity(0.14))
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
