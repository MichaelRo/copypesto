// SPDX-License-Identifier: MIT
import CoreGraphics
#if canImport(PestoExtensionCore)
import PestoExtensionCore
#else
import PestoCore
#endif

/// Card sizes, row counts and total keyboard height for the chosen `KeyboardSize` and device geometry.
/// `.system` matches Apple's native keyboard height (with the predictive bar on iPhone portrait) so switching between
/// the system keyboard and Pesto with the globe key does not shift the host app's layout.
public enum KeyboardLayout {
    public static let rootVerticalPadding: CGFloat = 6

    public static func rows(size: KeyboardSize, isRegular: Bool, isLandscape: Bool) -> Int {
        if isRegular || isLandscape { return 1 }
        return size == .small ? 1 : 2
    }

    public static func cardSize(size: KeyboardSize, isRegular: Bool) -> CGSize {
        if isRegular {
            let width: CGFloat = switch size {
            case .small: 180
            case .system: 240
            case .large: 260
            }
            return CGSize(width: width, height: (width / CardGridLayout.aspectRatio).rounded())
        }
        return switch size {
        case .small: CGSize(width: 140, height: 78)
        case .system: CGSize(width: 144, height: 79)
        case .large: CGSize(width: 180, height: 110)
        }
    }

    public static func nativeHeight(isRegular: Bool, isLandscape: Bool) -> CGFloat {
        if isRegular { return 312 }
        return isLandscape ? 175 : 260
    }

    public static func shelfHeight(size: KeyboardSize, isRegular: Bool, isLandscape: Bool) -> CGFloat {
        let count = rows(size: size, isRegular: isRegular, isLandscape: isLandscape)
        let card = cardSize(size: size, isRegular: isRegular)
        return CGFloat(count) * card.height + CGFloat(max(count - 1, 0)) * 6
    }

    /// The search page keeps this height (ADR 0022); only the snippet fill page, with its own field and letters,
    /// is taller.
    public static func totalHeight(
        size: KeyboardSize, isRegular: Bool, isLandscape: Bool, isFillingSnippet: Bool
    )
    -> CGFloat {
        if isFillingSnippet {
            return KeyboardSnippetPageMetrics.height(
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
