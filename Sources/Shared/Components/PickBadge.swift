// SPDX-License-Identifier: MIT
import SwiftUI

/// The number of a picked clip: its place when several are pasted or copied together. From two digits on it widens.
struct PickBadge: View {
    let number: Int
    let fill: Color
    let ink: Color
    /// A line around the badge, for a card that its picture or color fills: it can be the badge's own green.
    var isRinged = false
    /// The height of the badge, and the width of a one-digit one.
    var size: CGFloat = PickBadge.macSize

    static let macSize: CGFloat = 19
    static let macInset: CGFloat = 7

    private static let digitScale: CGFloat = 0.63
    private static let extraDigitWidth: CGFloat = 0.38

    var body: some View {
        Text(verbatim: "\(number)")
            .font(.system(size: size * Self.digitScale, weight: .bold, design: .rounded))
            .monospacedDigit()
            .foregroundStyle(ink)
            .contentTransition(.numericText(value: Double(number)))
            .lineLimit(1)
            .fixedSize()
            .frame(width: Self.width(of: number, size: size), height: size)
            .background(Capsule(style: .circular).fill(fill))
            .overlay {
                if isRinged { Capsule(style: .circular).strokeBorder(ink, lineWidth: 1) }
            }
    }

    /// What a card's content leaves free at its end for the badge `inset` from the card's edge. A card that is not
    /// picked yet keeps a one-digit badge's room for its empty circle.
    static func room(for number: Int?, size: CGFloat, inset: CGFloat, gap: CGFloat) -> CGFloat {
        inset + width(of: number ?? 1, size: size) + gap
    }

    static func width(of number: Int, size: CGFloat) -> CGFloat {
        size * (1 + extraDigitWidth * CGFloat(String(number).count - 1))
    }
}
