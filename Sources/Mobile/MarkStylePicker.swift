// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// How a card shows a clip's color mark: a tab, a tint or both (ADR 0095).
struct MarkStylePicker: View {
    let accent: Color
    @AppStorage(Setting.markStyle) private var markStyleRaw: String
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Mark style")
            HStack(spacing: 10) {
                ForEach(MarkStyleChoice.allCases, id: \.rawValue) { choice in
                    tile(for: choice)
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func tile(for choice: MarkStyleChoice) -> some View {
        let isSelected = MarkStyleChoice(stored: markStyleRaw) == choice
        let dark = colorScheme == .dark
        let style = MarkStyle.decide(
            choice: choice, kind: .textLike, isSelected: false, isCovered: false,
            accessibility: .init(increaseContrast: false, differentiateWithoutColor: false)
        )
        let display = CardMarkDisplay(mark: .teal, differentiateWithoutColor: false, increaseContrast: false)
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        return Button {
            withAnimation(Motion.animation(.pestoQuick)) {
                markStyleRaw = choice.rawValue
            }
        } label: {
            VStack(spacing: 6) {
                ZStack(alignment: .topLeading) {
                    shape.fill(dark ? Color.white.opacity(0.10) : .white)
                        .overlay {
                            if let display, style.showsTint {
                                shape.fill(
                                    CardMarkDot.fill(display, dark: dark)
                                        .opacity(MarkStyle.tintAlpha(dark: dark))
                                )
                            }
                        }
                    if let display, style.showsTab {
                        CardMarkTab(display: display, separator: nil)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        RoundedRectangle(cornerRadius: 2)
                            .fill(Color.primary.opacity(0.22))
                            .frame(width: 34, height: 4)
                        RoundedRectangle(cornerRadius: 2)
                            .fill(Color.primary.opacity(0.14))
                            .frame(width: 24, height: 4)
                    }
                    .padding(.top, 18)
                    .padding(.horizontal, 10)
                }
                .frame(height: 52)
                .clipShape(shape)
                .overlay(alignment: .center) {
                    shape.strokeBorder(
                        isSelected ? accent : Color.primary.opacity(0.14),
                        lineWidth: isSelected ? 2.5 : 0.75
                    )
                }
                Text(choice.title)
                    .font(.caption)
                    .fontWeight(isSelected ? .semibold : .regular)
                    .foregroundStyle(isSelected ? Color.primary : Color.secondary)
                    .lineLimit(1)
            }
        }
        .buttonStyle(.borderless)
        .accessibilityLabel(choice.title)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }
}
