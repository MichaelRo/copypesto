// SPDX-License-Identifier: MIT
import SwiftUI

/// The corner of a card while clips are picked: its number, or an empty circle until it has one.
struct CardPickMark: View {
    let number: Int?
    let isRinged: Bool
    let size: CGFloat
    @Environment(\.pestoAccent) private var accent
    @Environment(\.pestoAccentLabel) private var accentLabel
    @Environment(\.pestoSurface) private var surface
    @Environment(\.colorSchemeContrast) private var contrast

    private static let inset: CGFloat = 8

    static func reserve(for number: Int?, size: CGFloat) -> CGFloat {
        PickBadge.room(for: number, size: size, inset: inset, gap: 6) - CardMetrics.inset
    }

    var body: some View {
        Group {
            if let number {
                PickBadge(number: number, fill: accent, ink: accentLabel, isRinged: isRinged, size: size)
            } else {
                Circle()
                    .strokeBorder(contrast == .increased ? Color.primary.opacity(0.85) : .secondary, lineWidth: 1.5)
                    .background(Circle().fill(surface.opacity(0.75)))
                    .frame(width: size, height: size)
            }
        }
        .padding(Self.inset)
        .accessibilityHidden(true)
    }
}
