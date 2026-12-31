// SPDX-License-Identifier: MIT
import PestoMobileUI
import SwiftUI

struct KeyboardLoadingChips: View {
    let isDark: Bool

    var body: some View {
        HStack(spacing: 6) {
            ForEach([48.0, 68.0, 76.0], id: \.self) { width in
                Capsule()
                    .fill(Color.primary.opacity(isDark ? 0.07 : 0.055))
                    .frame(width: width, height: 28)
            }
            Spacer(minLength: 0)
            Capsule()
                .fill(Color.primary.opacity(isDark ? 0.08 : 0.06))
                .frame(width: 34, height: 30)
        }
        .frame(height: 30)
        .environment(\.layoutDirection, KeyboardLetters.isActiveLocaleRTL ? .rightToLeft : .leftToRight)
        .accessibilityHidden(true)
    }
}

struct KeyboardLoadingShelf: View {
    let rows: Int
    let card: CGSize
    let isDark: Bool
    let reduceTransparency: Bool
    @Environment(\.colorSchemeContrast) private var contrast

    private static let shape = RoundedRectangle(cornerRadius: CardGridLayout.cornerRadius, style: .continuous)

    var body: some View {
        let fillOpacity: Double = if isDark {
            reduceTransparency ? 0.14 : 0.065
        } else {
            reduceTransparency ? 0.90 : 0.72
        }
        HStack(alignment: .top, spacing: 6) {
            ForEach(0..<8, id: \.self) { _ in
                VStack(spacing: 6) {
                    ForEach(0..<rows, id: \.self) { _ in
                        Self.shape
                            .fill(Color.white.opacity(fillOpacity))
                            .overlay {
                                Self.shape.strokeBorder(
                                    Color.primary.opacity(contrast == .increased ? 0.25 : 0.08),
                                    lineWidth: 0.75
                                )
                            }
                            .frame(width: card.width, height: card.height)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .environment(\.layoutDirection, KeyboardLetters.isActiveLocaleRTL ? .rightToLeft : .leftToRight)
        .clipped()
        .accessibilityHidden(true)
    }
}
