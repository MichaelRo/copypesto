// SPDX-License-Identifier: MIT
import CoreGraphics

public enum CardGridLayout {
    public static let minimumCardWidth: CGFloat = 190
    public static let spacing: CGFloat = 12
    public static let margin: CGFloat = 16
    public static let cornerRadius: CGFloat = 12
    public static let aspectRatio: CGFloat = 10.0 / 9.0
    public static let autoScrollEdgeZone: CGFloat = 72
    public static let autoScrollMaxSpeed: CGFloat = 620

    public static func columnCount(width: CGFloat, isAccessibilitySize: Bool, isNarrowExtraLarge: Bool = false) -> Int {
        guard !isAccessibilitySize else { return 1 }
        guard width.isFinite, width > 0 else { return 2 }
        if isNarrowExtraLarge, width < 400 { return 1 }
        return max(2, Int((width + spacing) / (minimumCardWidth + spacing)))
    }

    public static func cardWidth(rowWidth: CGFloat, columns: Int) -> CGFloat {
        let count = CGFloat(max(columns, 1))
        return max(0, (rowWidth - spacing * (count - 1)) / count)
    }

    public static func cardHeight(forWidth width: CGFloat) -> CGFloat {
        width / aspectRatio
    }

    public static func lineLimit(height: CGFloat, lineHeight: CGFloat) -> Int {
        guard lineHeight > 0, height.isFinite else { return 1 }
        return max(1, Int(height / lineHeight))
    }

    /// Maps a point inside the padded `LazyVGrid` coordinate space to its card index in `O(1)` time.
    public static func cardIndex(
        at point: CGPoint,
        itemCount: Int,
        columns: Int,
        cardWidth: CGFloat,
        cardHeight: CGFloat,
        allowsGutter: Bool = false
    )
    -> Int? {
        guard itemCount > 0, columns >= 1, cardWidth > 0, cardHeight > 0,
              point.x.isFinite, point.y.isFinite, point.y >= 0 else { return nil }
        let count = CGFloat(columns)
        let totalWidth = count * cardWidth + max(0, count - 1) * spacing
        let resolvedX: CGFloat
        if allowsGutter {
            guard point.x >= -margin, point.x <= totalWidth + margin else { return nil }
            resolvedX = min(max(point.x, 0), totalWidth)
        } else {
            guard point.x >= 0, point.x <= totalWidth else { return nil }
            resolvedX = point.x
        }
        let stepX = cardWidth + spacing
        let stepY = cardHeight + spacing
        let column = min(columns - 1, max(0, Int(resolvedX / stepX)))
        let row = max(0, Int(point.y / stepY))
        if !allowsGutter {
            let xInCell = resolvedX - CGFloat(column) * stepX
            let yInCell = point.y - CGFloat(row) * stepY
            guard xInCell <= cardWidth, yInCell <= cardHeight else { return nil }
        }
        let index = row * columns + column
        return index < itemCount ? index : nil
    }

    /// Points-per-second vertical auto-scroll velocity while dragging near the top or bottom viewport edge.
    public static func edgeAutoScrollVelocity(
        touchY: CGFloat,
        visibleMinY: CGFloat,
        visibleMaxY: CGFloat,
        edgeZone: CGFloat = autoScrollEdgeZone,
        maxSpeed: CGFloat = autoScrollMaxSpeed
    )
    -> CGFloat {
        guard touchY.isFinite, visibleMinY.isFinite, visibleMaxY.isFinite,
              edgeZone.isFinite, maxSpeed.isFinite,
              visibleMaxY > visibleMinY, edgeZone > 0, maxSpeed > 0 else { return 0 }
        let effectiveZone = min(edgeZone, (visibleMaxY - visibleMinY) / 3)
        guard effectiveZone > 0 else { return 0 }
        if touchY > visibleMaxY - effectiveZone {
            let fraction = min(1, max(0, (touchY - (visibleMaxY - effectiveZone)) / effectiveZone))
            return fraction * fraction * maxSpeed
        }
        if touchY < visibleMinY + effectiveZone {
            let fraction = min(1, max(0, (visibleMinY + effectiveZone - touchY) / effectiveZone))
            return -(fraction * fraction) * maxSpeed
        }
        return 0
    }
}
