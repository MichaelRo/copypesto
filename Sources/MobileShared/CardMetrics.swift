// SPDX-License-Identifier: MIT
#if canImport(PestoExtensionCore)
import PestoExtensionCore
#else
import PestoCore
#endif
import SwiftUI
import Synchronization
import UIKit

/// Sizes on one card: Core's fixed steps scaled with the card's width (`CardTextScale`; `scaledFont` adds Dynamic
/// Type, capped at `maxTextScale`), and the whole lines of text that fit above the line of facts.
public struct CardMetrics {
    public static let inset: CGFloat = 12
    public static let compactInset: CGFloat = 10
    public static let footGap: CGFloat = 6
    public static let titleGap: CGFloat = 4

    public let width: CGFloat
    private let fixedHeight: CGFloat?
    private let category: UIContentSizeCategory

    public init(width: CGFloat, height: CGFloat? = nil, typeSize: DynamicTypeSize) {
        self.width = width
        fixedHeight = height
        category = UIContentSizeCategory(typeSize)
    }

    public static func compactLibraryHeight(width: CGFloat, typeSize: DynamicTypeSize) -> CGFloat? {
        let twoColumnWidth = 2 * CardGridLayout.minimumCardWidth + CardGridLayout.spacing
        guard typeSize.isAccessibilitySize, width > 0, width < twoColumnWidth else { return nil }
        let metrics = Self(width: width, typeSize: typeSize)
        let title = metrics.lineHeight(.footnote) + titleGap
        let footer = metrics.lineHeight(.caption1) + footGap
        let preview = 3 * metrics.lineHeight(.callout)
        let height = max(width * 0.68, 2 * inset + title + preview + footer).rounded(.up)
        return height < metrics.height ? height : nil
    }

    public var height: CGFloat {
        fixedHeight ?? CardGridLayout.cardHeight(forWidth: width)
    }

    /// True for compact search-tray cards (`<= 74 pt`) that use tighter vertical insets and single-line link details.
    public var isSearchCompact: Bool {
        fixedHeight.map { $0 <= 74 } ?? false
    }

    /// True when usable body height is tight (compact search tray, small/default iPhone keyboard, or iPad search),
    /// so specimens drop secondary eyebrows and tighten spacing before clipping.
    public var isShortCard: Bool {
        bodyHeight < 55
    }

    /// True when the card width is narrow (iPhone SE, keyboard small, or iPad 1/3 Split View).
    public var isNarrowCard: Bool {
        width < 155
    }

    /// Maximum whole rows of `rowHeight` that fit inside the usable body height after reserving `reserve`.
    public func rowBudget(rowHeight: CGFloat, reserve: CGFloat = 0, hasTitle: Bool = false) -> Int {
        let available = max(0, bodyHeight(hasTitle: hasTitle) - reserve)
        return max(1, Int((available / max(rowHeight, 1)).rounded(.down)))
    }

    /// Compact keyboard cards keep slightly tighter inner margins so large cards earn an extra readable text line.
    public var cardInset: CGFloat {
        guard let fixedHeight, fixedHeight < 140 else { return Self.inset }
        return Self.compactInset
    }

    public var verticalInset: CGFloat {
        isSearchCompact ? 6 : cardInset
    }

    public var effectiveFootGap: CGFloat {
        if isSearchCompact { return 2 }
        return fixedHeight.map { $0 < 140 ? CGFloat(4) : Self.footGap } ?? Self.footGap
    }

    public var effectiveTitleGap: CGFloat {
        isSearchCompact ? 1 : Self.titleGap
    }

    public static let maxTextScale: CGFloat = 1.6

    public func points(_ base: Double) -> CGFloat {
        CardTextScale.size(CGFloat(base), cardWidth: width)
    }

    public func lineHeight(_ style: UIFont.TextStyle) -> CGFloat {
        LineHeights.height(of: style, in: category)
    }

    public var bodyHeight: CGFloat {
        bodyHeight(hasTitle: false)
    }

    public func bodyHeight(hasTitle: Bool = false) -> CGFloat {
        let titleReserve = hasTitle ? lineHeight(.footnote) + effectiveTitleGap : 0
        let verticalPadding = verticalInset * 2
        return max(0, height - verticalPadding - effectiveFootGap - lineHeight(.caption1) - titleReserve)
    }

    public func lines(_ style: UIFont.TextStyle, hasTitle: Bool = false) -> Int {
        CardGridLayout.lineLimit(height: bodyHeight(hasTitle: hasTitle), lineHeight: lineHeight(style))
    }
}

/// The line height of a text style at a content size category, looked up once: every card on screen asks, on every
/// draw, and the answer changes only with the person's text size.
public enum LineHeights {
    private struct Key: Hashable {
        let style: UIFont.TextStyle
        let category: UIContentSizeCategory
    }

    private static let cache = Mutex<[Key: CGFloat]>([:])

    public static var cachedCount: Int {
        cache.withLock { $0.count }
    }

    public static func height(of style: UIFont.TextStyle, in category: UIContentSizeCategory) -> CGFloat {
        let key = Key(style: style, category: category)
        if let known = cache.withLock({ $0[key] }) { return known }
        let traits = UITraitCollection(preferredContentSizeCategory: category)
        let height = UIFont.preferredFont(forTextStyle: style, compatibleWith: traits).lineHeight
        cache.withLock { $0[key] = height }
        return height
    }
}
