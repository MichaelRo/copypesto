// SPDX-License-Identifier: MIT
import SwiftUI

/// A mark's dot in a card's line of facts (ADR 0089), or its shape under Differentiate Without Color, ringed in the
/// ground it sits on. Plain values in, so the Mac and iOS cards draw it alike; Core decides them (`CardMarkDisplay`,
/// `ClipMarkStyle`).
struct MarkGlyph: View {
    let fill: Color
    /// Light Yellow's dark edge: no yellow reads on a light ground without it.
    let stroke: Color?
    let ring: Color
    let diameter: CGFloat
    let ringWidth: CGFloat
    let figure: MarkFigure.Kind

    var body: some View {
        let shape = MarkFigure(kind: figure)
        ZStack {
            shape.fill(ring)
                .frame(width: diameter + 2 * ringWidth, height: diameter + 2 * ringWidth)
            shape.fill(fill)
                .frame(width: diameter, height: diameter)
            if let stroke {
                shape.stroke(stroke, lineWidth: 1)
                    .frame(width: diameter - 1, height: diameter - 1)
            }
        }
        .accessibilityHidden(true)
    }
}

/// The short tab a marked card carries flush with its top edge, so marked clips can be found along a row.
struct MarkTab: View {
    let fill: Color
    let stroke: Color?
    /// The card's own ground around the tab, on a picture or a color that could match it.
    let separator: Color?
    let separatorWidth: CGFloat
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        let shape = UnevenRoundedRectangle(bottomLeadingRadius: 1.5, bottomTrailingRadius: 1.5)
        shape.fill(fill)
            .overlay {
                if let stroke { shape.strokeBorder(stroke, lineWidth: 1) }
            }
            .frame(width: width, height: height)
            .background(alignment: .top) {
                if let separator {
                    shape.fill(separator)
                        .frame(width: width + 2 * separatorWidth, height: height + separatorWidth)
                }
            }
            .accessibilityHidden(true)
    }
}

/// The six figures a mark takes under Differentiate Without Color, each filling a square.
struct MarkFigure: Shape {
    enum Kind: String {
        case circle, triangle, square, diamond, hexagon, star
    }

    let kind: Kind

    func path(in rect: CGRect) -> Path {
        func point(_ across: CGFloat, _ down: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + across * rect.width, y: rect.minY + down * rect.height)
        }
        switch kind {
        case .circle:
            return Path(ellipseIn: rect)
        case .square:
            return Path(rect.insetBy(dx: rect.width * 0.08, dy: rect.height * 0.08))
        case .triangle:
            return polygon([point(0.5, 0.02), point(1, 0.92), point(0, 0.92)])
        case .diamond:
            return polygon([point(0.5, 0), point(1, 0.5), point(0.5, 1), point(0, 0.5)])
        case .hexagon:
            return polygon([
                point(0.25, 0.07), point(0.75, 0.07), point(1, 0.5), point(0.75, 0.93), point(0.25, 0.93),
                point(0, 0.5)
            ])
        case .star:
            let points = (0..<10).map { index -> CGPoint in
                let radius: CGFloat = index.isMultiple(of: 2) ? 0.5 : 0.21
                let angle = CGFloat(index) * .pi / 5 - .pi / 2
                return point(0.5 + radius * cos(angle), 0.53 + radius * sin(angle))
            }
            return polygon(points)
        }
    }

    private func polygon(_ points: [CGPoint]) -> Path {
        var path = Path()
        path.addLines(points)
        path.closeSubpath()
        return path
    }
}
