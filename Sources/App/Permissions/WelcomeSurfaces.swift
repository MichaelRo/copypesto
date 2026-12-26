// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// The welcome's cards: the theme's card fill on its ground, with a border that firms up under Increase Contrast.
private struct WelcomeCard: ViewModifier {
    @AppStorage(Setting.appTheme) private var themeRaw: String
    @AppStorage(Setting.appThemeDark) private var darkThemeRaw: String
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    let radius: CGFloat

    func body(content: Content) -> some View {
        let dark = scheme == .dark
        let theme = AppTheme.resolve(light: themeRaw, dark: darkThemeRaw, isDark: dark)
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background(shape.fill(Color(hex: theme.cardHex(dark: dark)) ?? .opaqueSurface))
            .overlay(shape.strokeBorder(.primary.opacity(contrast == .increased ? 0.6 : 0.13)))
    }
}

/// A card that asks for something, washed in the color of what it says: the accent for the invitation, amber for a
/// permission that is off.
private struct WelcomeCallout: ViewModifier {
    @Environment(\.colorSchemeContrast) private var contrast
    let tint: Color
    let radius: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background(shape.fill(tint.opacity(0.13)))
            .overlay(shape.strokeBorder(tint.opacity(contrast == .increased ? 1 : 0.55)))
    }
}

/// The quiet button beside a `pestoProminent` one, in the same shape.
struct WelcomeQuietButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorSchemeContrast) private var contrast

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        configuration.label
            .padding(.horizontal, 16)
            .padding(.vertical, 7)
            .background(.primary.opacity(configuration.isPressed ? 0.18 : 0.10), in: shape)
            .overlay { if contrast == .increased { shape.strokeBorder(.primary.opacity(0.6)) } }
            .opacity(isEnabled ? 1 : 0.4)
            .contentShape(shape)
    }
}

extension View {
    @ViewBuilder
    func welcomeCard(radius: CGFloat = 14, isOn: Bool = true) -> some View {
        if isOn { modifier(WelcomeCard(radius: radius)) } else { self }
    }

    func welcomeCallout(_ tint: Color, radius: CGFloat = 18) -> some View {
        modifier(WelcomeCallout(tint: tint, radius: radius))
    }
}
