// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// The jar emblem and wordmark at the top of the iPhone and iPad welcome, mirroring the Mac welcome's header.
struct MobileWelcomeBrand: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.pestoAccent) private var accent

    var body: some View {
        HStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 9, style: .continuous)
                    .fill((Color(hex: BrandPalette.accentLight) ?? accent).gradient)
                Image("PestoJar")
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .foregroundStyle(Color(hex: BrandPalette.parmesan) ?? .white)
                    .padding(6)
            }
            .frame(width: 34, height: 34)
            Image("PestoWordmark")
                .renderingMode(.template)
                .resizable()
                .scaledToFit()
                .frame(height: 24)
                .foregroundStyle(
                    Color(hex: scheme == .dark ? BrandPalette.parmesan : BrandPalette.accentLight) ?? accent
                )
                .offset(y: 2)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Pesto")
        .accessibilityAddTraits(.isImage)
    }
}

/// Crisp theme-matched card surface for the iOS welcome, with a firmer border under Increase Contrast.
private struct MobileWelcomeCard: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.pestoCardFill) private var cardFill
    let radius: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let fill = cardFill ?? (scheme == .dark ? Color.white.opacity(0.09) : .white)
        content
            .background(shape.fill(fill))
            .clipShape(shape)
            .overlay(shape.strokeBorder(.primary.opacity(contrast == .increased ? 0.6 : 0.12), lineWidth: 1))
    }
}

/// Accent-tinted invitation card for the iOS welcome, matching the Mac welcome's callout surface.
private struct MobileWelcomeCallout: ViewModifier {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    let tint: Color
    let radius: CGFloat

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background(shape.fill(tint.opacity(scheme == .dark ? 0.16 : 0.11)))
            .clipShape(shape)
            .overlay(shape.strokeBorder(tint.opacity(contrast == .increased ? 1 : 0.45), lineWidth: 1))
    }
}

/// Touch-down highlight for interactive rows inside a custom welcome card, matching native iOS List/Form row feedback.
struct WelcomeRowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .background(Color.primary.opacity(configuration.isPressed ? 0.06 : 0))
    }
}

extension View {
    func welcomeCard(radius: CGFloat = 16) -> some View {
        modifier(MobileWelcomeCard(radius: radius))
    }

    func welcomeCallout(_ tint: Color, radius: CGFloat = 18) -> some View {
        modifier(MobileWelcomeCallout(tint: tint, radius: radius))
    }
}
