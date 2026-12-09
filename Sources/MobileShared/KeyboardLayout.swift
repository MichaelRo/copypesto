// SPDX-License-Identifier: MIT
import CoreGraphics
import PestoCore

/// Card sizes, row counts and total keyboard height for the chosen `KeyboardSize` and device geometry.
/// `.system` matches Apple's native keyboard height (with the predictive bar on iPhone portrait) so switching between
/// the system keyboard and Pesto with the globe key does not shift the host app's layout.
enum KeyboardLayout {
    static let rootVerticalPadding: CGFloat = 6

    static func rows(size: KeyboardSize, isRegular: Bool, isLandscape: Bool) -> Int {
        if isRegular || isLandscape { return 1 }
        return size == .small ? 1 : 2
    }

    static func cardSize(size: KeyboardSize, isRegular: Bool) -> CGSize {
        if isRegular {
            let width: CGFloat = switch size {
            case .small: 180
            case .system: 240
            case .medium: 228
            case .large: 260
            }
            return CGSize(width: width, height: (width / CardGridLayout.aspectRatio).rounded())
        }
        return switch size {
        case .small: CGSize(width: 140, height: 78)
        case .system: CGSize(width: 144, height: 79)
        case .medium: CGSize(width: 150, height: 88)
        case .large: CGSize(width: 180, height: 110)
        }
    }

    static func nativeHeight(isRegular: Bool, isLandscape: Bool) -> CGFloat {
        if isRegular { return 312 }
        return isLandscape ? 175 : 260
    }

    static func shelfHeight(size: KeyboardSize, isRegular: Bool, isLandscape: Bool) -> CGFloat {
        let count = rows(size: size, isRegular: isRegular, isLandscape: isLandscape)
        let card = cardSize(size: size, isRegular: isRegular)
        return CGFloat(count) * card.height + CGFloat(max(count - 1, 0)) * 6
    }

    /// The search page keeps this height (ADR 0114); only the snippet fill page, with its own field and letters,
    /// is taller.
    static func totalHeight(
        size: KeyboardSize, isRegular: Bool, isLandscape: Bool, isFillingSnippet: Bool
    )
    -> CGFloat {
        if isFillingSnippet {
            return KeyboardSearchMetrics.snippetPageHeight(
                size: size,
                isRegular: isRegular,
                isLandscape: isLandscape
            )
        }
        if size == .system {
            return nativeHeight(isRegular: isRegular, isLandscape: isLandscape)
        }
        let chrome: CGFloat = 96
        return chrome + shelfHeight(size: size, isRegular: isRegular, isLandscape: isLandscape)
    }
}
