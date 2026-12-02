// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// A card's mark dot on iOS (ADR 0089), in the colors of the appearance it is drawn in, ringed in the ground under it.
struct CardMarkDot: View {
    @Environment(\.colorScheme) private var colorScheme
    let display: CardMarkDisplay
    let ring: Color

    var body: some View {
        let dark = colorScheme == .dark
        MarkGlyph(
            fill: Self.fill(display, dark: dark), stroke: Self.stroke(display, dark: dark), ring: ring,
            diameter: display.dotDiameter, ringWidth: display.ringWidth, figure: Self.figure(display)
        )
    }

    static func fill(_ display: CardMarkDisplay, dark: Bool) -> Color {
        ClipMarkStyle.hex(display.mark, dark: dark).flatMap { Color(hex: $0) } ?? .clear
    }

    static func stroke(_ display: CardMarkDisplay, dark: Bool) -> Color? {
        ClipMarkStyle.needsStroke(display.mark, dark: dark) ? Color(hex: ClipMarkStyle.strokeHex) : nil
    }

    static func figure(_ display: CardMarkDisplay) -> MarkFigure.Kind {
        guard display.usesShape, let shape = ClipMarkStyle.shape(display.mark) else { return .circle }
        return MarkFigure.Kind(rawValue: shape.rawValue) ?? .circle
    }
}

/// A card's mark tab on iOS, flush with its top edge and in from its leading corner.
struct CardMarkTab: View {
    @Environment(\.colorScheme) private var colorScheme
    let display: CardMarkDisplay
    let separator: Color?

    var body: some View {
        let dark = colorScheme == .dark
        MarkTab(
            fill: CardMarkDot.fill(display, dark: dark), stroke: CardMarkDot.stroke(display, dark: dark),
            separator: separator, separatorWidth: display.tabSeparator, width: CardMarkDisplay.tabWidth,
            height: display.tabHeight
        )
        .padding(.leading, CardMarkDisplay.tabInset)
    }
}
