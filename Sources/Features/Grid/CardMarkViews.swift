// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

extension CardMarkDisplay {
    func fill(dark: Bool) -> Color {
        ClipMarkStyle.hex(mark, dark: dark).flatMap { Color(hex: $0) } ?? .clear
    }

    func stroke(dark: Bool) -> Color? {
        ClipMarkStyle.needsStroke(mark, dark: dark) ? Color(hex: ClipMarkStyle.strokeHex) : nil
    }

    var figure: MarkFigure.Kind {
        guard usesShape, let shape = ClipMarkStyle.shape(mark) else { return .circle }
        return MarkFigure.Kind(rawValue: shape.rawValue) ?? .circle
    }

    init?(mark: ClipMark?, differentiateWithoutColor: Bool, contrast: ColorSchemeContrast) {
        self.init(
            mark: mark, differentiateWithoutColor: differentiateWithoutColor, increaseContrast: contrast == .increased
        )
    }
}

/// A card's mark dot, in the colors of the appearance it is drawn in (a color card's own, inside its line of facts).
struct CardMarkDot: View {
    @Environment(\.colorScheme) private var colorScheme
    let display: CardMarkDisplay
    let ring: Color

    var body: some View {
        let dark = colorScheme == .dark
        MarkGlyph(
            fill: display.fill(dark: dark), stroke: display.stroke(dark: dark), ring: ring,
            diameter: display.dotDiameter, ringWidth: display.ringWidth, figure: display.figure
        )
    }
}

/// A card's mark tab, flush with its top edge and in from its leading corner.
struct CardMarkTab: View {
    @Environment(\.colorScheme) private var colorScheme
    let display: CardMarkDisplay
    /// The card's ground, set on a picture or a color card where the tab could match what is under it.
    let separator: Color?

    var body: some View {
        let dark = colorScheme == .dark
        MarkTab(
            fill: display.fill(dark: dark), stroke: display.stroke(dark: dark), separator: separator,
            separatorWidth: display.tabSeparator, width: CardMarkDisplay.tabWidth, height: display.tabHeight
        )
        .padding(.leading, CardMarkDisplay.tabInset)
    }
}
