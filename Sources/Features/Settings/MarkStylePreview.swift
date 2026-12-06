// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// Shows how a card draws a clip's color mark: a tab, a tint wash, or both (ADR 0095).
struct MarkStylePreview: View {
    @Environment(\.colorScheme) private var colorScheme
    let choice: MarkStyleChoice

    var body: some View {
        let dark = colorScheme == .dark
        let style = MarkStyle.decide(
            choice: choice, kind: .textLike, isSelected: false, isCovered: false,
            accessibility: .init(increaseContrast: false, differentiateWithoutColor: false)
        )
        let display = CardMarkDisplay(mark: .teal, differentiateWithoutColor: false, increaseContrast: false)
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        ZStack(alignment: .topLeading) {
            shape.fill(dark ? Color.white.opacity(0.10) : .white)
                .overlay {
                    if let display, style.showsTint {
                        shape.fill(display.fill(dark: dark).opacity(MarkStyle.tintAlpha(dark: dark)))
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
            .padding(.top, 16)
            .padding(.horizontal, 10)
        }
        .clipShape(shape)
    }
}
