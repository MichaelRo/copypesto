// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// The shelf surface (ADR 0013): a plain ground that is the theme's own colour, or Liquid Glass (a material before
/// macOS 26), either carrying a wash of the focused card's source app colour. Reduce Transparency always gives the
/// plain ground; the glass is chrome and never goes on a card.
struct ShelfBackground: View {
    var glow = ShelfGlow()
    @State private var animatedColor: Color = .clear
    @State private var pendingWashTask: Task<Void, Never>?
    @AppStorage(Setting.appTheme) private var themeRaw: String
    @AppStorage(Setting.appThemeDark) private var darkThemeRaw: String
    @Environment(\.shelfDrawsGlass) private var drawsGlassSetting
    @Environment(\.colorScheme) private var scheme

    private var drawsGlass: Bool {
        drawsGlassSetting ?? false
    }

    var body: some View {
        base
            .overlay { wash }
            .onChange(of: glow.color) { _, newColor in
                pendingWashTask?.cancel()
                pendingWashTask = Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(60))
                    guard !Task.isCancelled else { return }
                    withAnimation(Motion.animation(.pestoWash)) { animatedColor = newColor }
                }
            }
            .onDisappear {
                pendingWashTask?.cancel()
                pendingWashTask = nil
            }
    }

    @ViewBuilder
    private var base: some View {
        if drawsGlass {
            glass.overlay { ThemeTintLayer(themeRaw: themeRaw, darkThemeRaw: darkThemeRaw) }
        } else {
            Rectangle().fill(solidGround)
        }
    }

    @ViewBuilder
    private var glass: some View {
        if #available(macOS 26, *) {
            Rectangle().fill(.clear).glassEffect(.regular, in: .rect)
        } else {
            Rectangle().adaptiveMaterialFill()
        }
    }

    /// The wash of the theme is part of this colour, so what `AppThemeTests` checks is what is drawn.
    private var solidGround: Color {
        let dark = scheme == .dark
        let theme = AppTheme.resolve(light: themeRaw, dark: darkThemeRaw, isDark: dark)
        return Color(hex: theme.groundHex(dark: dark)) ?? Color.opaqueSurface
    }

    @ViewBuilder
    private var wash: some View {
        if animatedColor != .clear {
            let opacity = ShelfSurface.wash(solid: !drawsGlass)
            MeshGradient(
                width: 3,
                height: 2,
                points: [[0, 0], [0.5, 0], [1, 0], [0, 1], [0.5, 1], [1, 1]],
                colors: [
                    .clear, animatedColor.opacity(opacity.topLeading), .clear,
                    animatedColor.opacity(opacity.bottomLeading), .clear, animatedColor.opacity(opacity.bottomTrailing)
                ]
            )
            .allowsHitTesting(false)
        }
    }
}

extension View {
    /// Tells the shelf and its cards which surface is chosen, folding in Reduce Transparency.
    func shelfSurfaceEnvironment() -> some View {
        modifier(ShelfSurfaceEnvironment())
    }
}

private struct ShelfSurfaceEnvironment: ViewModifier {
    @AppStorage(Setting.shelfSurface) private var surfaceRaw: String
    @AppStorage(Setting.appTheme) private var themeRaw: String
    @AppStorage(Setting.appThemeDark) private var darkThemeRaw: String
    @Environment(\.accessibilityReduceTransparency) private var systemReduceTransparency
    @Environment(\.reduceTransparencyOverride) private var reduceTransparencyOverride
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        let drawsGlass = ShelfSurface.drawsGlass(
            stored: surfaceRaw, reduceTransparency: reduceTransparencyOverride ?? systemReduceTransparency
        )
        let dark = scheme == .dark
        let theme = AppTheme.resolve(light: themeRaw, dark: darkThemeRaw, isDark: dark)
        return content
            .environment(\.shelfDrawsGlass, drawsGlass)
            .environment(\.pestoResolvedTheme, theme)
            .environment(
                \.pestoCardFill,
                theme.solidShelfCardHex(dark: dark, drawsGlass: drawsGlass).flatMap { Color(hex: $0) }
            )
    }
}

extension EnvironmentValues {
    @Entry var pestoResolvedTheme: AppTheme?
}
