// SPDX-License-Identifier: MIT
import SwiftUI

/// A mark's dot in a card's line of facts (ADR 0015), or its shape under Differentiate Without Color, ringed in the
/// ground it sits on. Plain values in, so the Mac and iOS cards draw it alike; Core decides them (`CardMarkDisplay`,
/// `ClipMarkStyle`).
public struct MarkGlyph: View {
    public let fill: Color
    /// Light Yellow's dark edge: no yellow reads on a light ground without it.
    public let stroke: Color?
    public let ring: Color
    public let diameter: CGFloat
    public let ringWidth: CGFloat
    public let figure: MarkFigure.Kind

    public init(
        fill: Color,
        stroke: Color?,
        ring: Color,
        diameter: CGFloat,
        ringWidth: CGFloat,
        figure: MarkFigure.Kind
    ) {
        self.fill = fill
        self.stroke = stroke
        self.ring = ring
        self.diameter = diameter
        self.ringWidth = ringWidth
        self.figure = figure
    }

    public var body: some View {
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
public struct MarkTab: View {
    public let fill: Color
    public let stroke: Color?
    /// The card's own ground around the tab, on a picture or a color that could match it.
    public let separator: Color?
    public let separatorWidth: CGFloat
    public let width: CGFloat
    public let height: CGFloat

    public init(
        fill: Color,
        stroke: Color?,
        separator: Color?,
        separatorWidth: CGFloat,
        width: CGFloat,
        height: CGFloat
    ) {
        self.fill = fill
        self.stroke = stroke
        self.separator = separator
        self.separatorWidth = separatorWidth
        self.width = width
        self.height = height
    }

    public var body: some View {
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

/// The ten figures a mark takes under Differentiate Without Color, each filling a square (ADR 0015).
public struct MarkFigure: Shape {
    public enum Kind: String, Sendable {
        case circle, triangle, square, diamond, hexagon, star, heart, drop, cross, crescent
    }

    public let kind: Kind

    public init(kind: Kind) {
        self.kind = kind
    }

    public func path(in rect: CGRect) -> Path {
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
        case .heart:
            var path = Path()
            path.move(to: point(0.5, 0.94))
            path.addCurve(to: point(0.04, 0.34), control1: point(0.3, 0.8), control2: point(0.04, 0.58))
            path.addCurve(to: point(0.5, 0.24), control1: point(0.04, 0.1), control2: point(0.4, 0.04))
            path.addCurve(to: point(0.96, 0.34), control1: point(0.6, 0.04), control2: point(0.96, 0.1))
            path.addCurve(to: point(0.5, 0.94), control1: point(0.96, 0.58), control2: point(0.7, 0.8))
            path.closeSubpath()
            return path
        case .drop:
            var path = Path()
            path.move(to: point(0.5, 0.02))
            path.addCurve(to: point(0.86, 0.62), control1: point(0.62, 0.3), control2: point(0.86, 0.42))
            path.addCurve(to: point(0.5, 0.98), control1: point(0.86, 0.82), control2: point(0.7, 0.98))
            path.addCurve(to: point(0.14, 0.62), control1: point(0.3, 0.98), control2: point(0.14, 0.82))
            path.addCurve(to: point(0.5, 0.02), control1: point(0.14, 0.42), control2: point(0.38, 0.3))
            path.closeSubpath()
            return path
        case .cross:
            return polygon([
                point(0.35, 0.04), point(0.65, 0.04), point(0.65, 0.35), point(0.96, 0.35), point(0.96, 0.65),
                point(0.65, 0.65), point(0.65, 0.96), point(0.35, 0.96), point(0.35, 0.65), point(0.04, 0.65),
                point(0.04, 0.35), point(0.35, 0.35)
            ])
        case .crescent:
            let disc = Path(ellipseIn: rect.insetBy(dx: rect.width * 0.04, dy: rect.height * 0.04))
            let bite = Path(ellipseIn: CGRect(
                x: rect.minX + rect.width * 0.34, y: rect.minY, width: rect.width * 0.82, height: rect.height * 0.82
            ))
            return disc.subtracting(bite)
        }
    }

    private func polygon(_ points: [CGPoint]) -> Path {
        var path = Path()
        path.addLines(points)
        path.closeSubpath()
        return path
    }
}
