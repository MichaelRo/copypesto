// SPDX-License-Identifier: MIT
#if canImport(PestoExtensionCore)
import PestoExtensionCore
#else
import PestoCore
#endif
import SwiftUI

/// A card's mark dot on iOS (ADR 0015), in the colors of the appearance it is drawn in, ringed in the ground under it.
public struct CardMarkDot: View {
    @Environment(\.colorScheme) private var colorScheme
    public let display: CardMarkDisplay
    public let ring: Color

    public init(display: CardMarkDisplay, ring: Color) {
        self.display = display
        self.ring = ring
    }

    public var body: some View {
        let dark = colorScheme == .dark
        MarkGlyph(
            fill: Self.fill(display, dark: dark), stroke: Self.stroke(display, dark: dark), ring: ring,
            diameter: display.dotDiameter, ringWidth: display.ringWidth, figure: Self.figure(display)
        )
    }

    public static func fill(_ display: CardMarkDisplay, dark: Bool) -> Color {
        ClipMarkStyle.hex(display.mark, dark: dark).flatMap { Color(hex: $0) } ?? .clear
    }

    public static func stroke(_ display: CardMarkDisplay, dark: Bool) -> Color? {
        ClipMarkStyle.needsStroke(display.mark, dark: dark) ? Color(hex: ClipMarkStyle.strokeHex) : nil
    }

    public static func figure(_ display: CardMarkDisplay) -> MarkFigure.Kind {
        guard display.usesShape, let shape = ClipMarkStyle.shape(display.mark) else { return .circle }
        return MarkFigure.Kind(rawValue: shape.rawValue) ?? .circle
    }
}

/// A card's mark tab on iOS, flush with its top edge and in from its leading corner.
public struct CardMarkTab: View {
    @Environment(\.colorScheme) private var colorScheme
    public let display: CardMarkDisplay
    public let separator: Color?

    public init(display: CardMarkDisplay, separator: Color?) {
        self.display = display
        self.separator = separator
    }

    public var body: some View {
        let dark = colorScheme == .dark
        MarkTab(
            fill: CardMarkDot.fill(display, dark: dark), stroke: CardMarkDot.stroke(display, dark: dark),
            separator: separator, separatorWidth: display.tabSeparator, width: CardMarkDisplay.tabWidth,
            height: display.tabHeight
        )
        .padding(.leading, CardMarkDisplay.tabInset)
    }
}
