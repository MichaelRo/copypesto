// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// Three miniature shelf previews for System, Light, and Dark appearance, matching the Theme and Mark Style pickers.
struct MobileAppearancePicker: View {
    @Binding var selection: String
    let lightTheme: AppTheme
    let darkTheme: AppTheme
    @Environment(\.pestoAccent) private var accent
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Group {
            if typeSize.isAccessibilitySize {
                LazyVGrid(
                    columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)],
                    spacing: 12
                ) {
                    ForEach(AppearanceMode.allCases, id: \.rawValue) { mode in
                        tile(mode)
                    }
                }
            } else {
                HStack(spacing: 10) {
                    ForEach(AppearanceMode.allCases, id: \.rawValue) { mode in
                        tile(mode)
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func tile(_ mode: AppearanceMode) -> some View {
        let current = AppearanceMode(rawValue: selection) ?? .system
        let isSelected = current == mode
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        return Button {
            selection = mode.rawValue
        } label: {
            VStack(spacing: 6) {
                preview(for: mode)
                    .aspectRatio(1.45, contentMode: .fit)
                    .clipShape(shape)
                    .overlay(shape.strokeBorder(
                        isSelected ? accent : Color.primary.opacity(0.14),
                        lineWidth: isSelected ? 2.5 : 0.75
                    ))
                Text(mode.label)
                    .font(.caption)
                    .fontWeight(isSelected ? .semibold : .regular)
                    .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.75)
            }
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(Text(mode.label))
        .accessibilityIdentifier("settings-appearance-\(mode.rawValue)")
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    @ViewBuilder
    private func preview(for mode: AppearanceMode) -> some View {
        switch mode {
        case .light:
            shelfScene(theme: lightTheme, dark: false)
        case .dark:
            shelfScene(theme: darkTheme, dark: true)
        case .system:
            GeometryReader { geo in
                ZStack {
                    shelfScene(theme: lightTheme, dark: false)
                    shelfScene(theme: darkTheme, dark: true)
                        .mask(
                            HStack(spacing: 0) {
                                Color.clear.frame(width: geo.size.width / 2)
                                Color.black
                            }
                        )
                    Rectangle()
                        .fill(Color.primary.opacity(0.16))
                        .frame(width: 1)
                        .frame(maxHeight: .infinity)
                }
            }
        }
    }

    private func shelfScene(theme: AppTheme, dark: Bool) -> some View {
        let ground = Color(hex: theme.groundHex(dark: dark)) ?? (dark ? .black : .white)
        let tint = Color(hex: theme.accentHex(dark: dark)) ?? accent
        let card = dark ? Color.white.opacity(0.10) : Color.white
        let ink = dark ? Color.white.opacity(0.45) : Color.black.opacity(0.28)
        return ZStack {
            ground
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 4) {
                    Capsule().fill(tint.opacity(0.85)).frame(width: 18, height: 6)
                    Capsule().fill(card).frame(width: 16, height: 6)
                    Spacer(minLength: 0)
                }
                HStack(spacing: 5) {
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(card)
                        .overlay(alignment: .topLeading) {
                            VStack(alignment: .leading, spacing: 3) {
                                Capsule().fill(ink).frame(width: 18, height: 3)
                                Capsule().fill(ink.opacity(0.6)).frame(width: 12, height: 2.5)
                            }
                            .padding(5)
                        }
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(card)
                        .overlay(alignment: .topLeading) {
                            VStack(alignment: .leading, spacing: 3) {
                                Capsule().fill(ink).frame(width: 14, height: 3)
                                Capsule().fill(ink.opacity(0.6)).frame(width: 20, height: 2.5)
                            }
                            .padding(5)
                        }
                }
            }
            .padding(7)
        }
    }
}
