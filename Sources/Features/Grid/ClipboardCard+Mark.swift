// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SwiftUI

extension ClipboardCard {
    var markDisplay: CardMarkDisplay? {
        CardMarkDisplay(
            mark: item.mark,
            differentiateWithoutColor: differentiateWithoutColorOverride ?? systemDifferentiateWithoutColor,
            contrast: contrast
        )
    }

    /// Which parts of the mark this card draws (ADR 0015).
    var markStyle: MarkStyle {
        MarkStyle.decide(
            choice: .both,
            kind: MarkStyle.kind(
                type: item.type, showsPicture: hasVisualFullBleed || (item.type == .file && shownThumbnail != nil)
            ),
            isSelected: isSelected, isCovered: hidesItsContent,
            accessibility: .init(
                increaseContrast: contrast == .increased,
                differentiateWithoutColor: differentiateWithoutColorOverride ?? systemDifferentiateWithoutColor
            )
        )
    }

    /// The wash of the mark's color over the card's fill, when this card takes one.
    var markTint: Color? {
        guard let markDisplay, markStyle.showsTint else { return nil }
        let dark = colorScheme == .dark
        return markDisplay.fill(dark: dark).opacity(MarkStyle.tintAlpha(dark: dark))
    }

    /// A picture or a color fills the card to its edges, and could be the tab's own color: a line of the card's
    /// ground keeps them apart there.
    @ViewBuilder
    var markTab: some View {
        if let markDisplay, markStyle.showsTab {
            CardMarkTab(display: markDisplay, separator: item.type == .image || item.type == .color ? surface : nil)
        }
    }
}

/// A mark's dot for a menu item. Not a template, so the menu keeps its color; drawn when the menu draws, so it takes
/// the menu's own appearance.
enum MarkMenuImage {
    static func make(_ mark: ClipMark) -> NSImage {
        let image = NSImage(size: NSSize(width: 12, height: 12), flipped: false) { rect in
            let dark = NSAppearance.currentDrawing().bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            let dot = NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1))
            color(ClipMarkStyle.hex(mark, dark: dark))?.setFill()
            dot.fill()
            if ClipMarkStyle.needsStroke(mark, dark: dark) {
                color(ClipMarkStyle.strokeHex)?.setStroke()
                dot.lineWidth = 1
                dot.stroke()
            }
            return true
        }
        image.isTemplate = false
        image.accessibilityDescription = mark.name
        return image
    }

    private static func color(_ hex: String?) -> NSColor? {
        guard let parsed = hex.flatMap(HexColorParser.parse) else { return nil }
        return NSColor(
            srgbRed: CGFloat(parsed.red), green: CGFloat(parsed.green), blue: CGFloat(parsed.blue), alpha: 1
        )
    }
}
