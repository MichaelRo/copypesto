// SPDX-License-Identifier: MIT
import CoreGraphics
import PestoCore

/// The search page's sizes: iOS key metrics and a one-row results tray.
/// The letter area has a fixed height, so a four-row script (Thai) gets shorter keys instead of a taller keyboard.
enum KeyboardSearchMetrics {
    static func resultCard(size: KeyboardSize, isRegular: Bool) -> CGSize {
        if isRegular { return CGSize(width: 160, height: (size == .small || size == .system) ? 80 : 92) }
        return switch size {
        case .small, .system: CGSize(width: 144, height: 68)
        case .medium: CGSize(width: 150, height: 72)
        case .large: CGSize(width: 160, height: 74)
        }
    }

    static func fieldHeight(isRegular: Bool, isLandscape: Bool) -> CGFloat {
        isRegular ? 40 : isLandscape ? 32 : 34
    }

    static func rowGap(isRegular: Bool, isLandscape: Bool) -> CGFloat {
        isRegular ? 8 : isLandscape ? 6 : 8
    }

    static func keyGap(isRegular: Bool) -> CGFloat {
        isRegular ? 8 : 6
    }

    static func letterAreaHeight(isRegular: Bool, isLandscape: Bool) -> CGFloat {
        let key: CGFloat = isRegular ? 52 : isLandscape ? 34 : 42
        return key * 3 + rowGap(isRegular: isRegular, isLandscape: isLandscape) * 2
    }

    static func keyHeight(rowCount: Int, isRegular: Bool, isLandscape: Bool) -> CGFloat {
        keyHeight(
            rowCount: rowCount,
            area: letterAreaHeight(isRegular: isRegular, isLandscape: isLandscape),
            rowGap: rowGap(isRegular: isRegular, isLandscape: isLandscape)
        )
    }

    /// A script with four rows (Thai) or the numbers fit the same area as three rows of letters.
    static func keyHeight(rowCount: Int, area: CGFloat, rowGap: CGFloat) -> CGFloat {
        let rows = CGFloat(max(rowCount, 1))
        return ((area - rowGap * (rows - 1)) / rows).rounded(.down)
    }

    static func bottomKeyHeight(isRegular: Bool, isLandscape: Bool) -> CGFloat {
        isRegular ? 52 : isLandscape ? 34 : 42
    }

    static func trayHeight(size: KeyboardSize, isRegular: Bool, isLandscape: Bool) -> CGFloat {
        let card = landscapeAdjusted(resultCard(size: size, isRegular: isRegular), isLandscape: isLandscape)
        return card.height + 8
    }

    static func landscapeAdjusted(_ card: CGSize, isLandscape: Bool) -> CGSize {
        isLandscape ? CGSize(width: 140, height: 64) : card
    }

    static func sectionSpacing(isRegular: Bool, isLandscape _: Bool) -> CGFloat {
        isRegular ? 9 : 5
    }

    static func verticalPadding(isRegular: Bool, isLandscape: Bool) -> CGFloat {
        isRegular ? 9 : isLandscape ? 4 : 4
    }

    static func snippetPageHeight(size: KeyboardSize, isRegular: Bool, isLandscape: Bool) -> CGFloat {
        let spacing = sectionSpacing(isRegular: isRegular, isLandscape: isLandscape)
        let edges = 2 * (verticalPadding(isRegular: isRegular, isLandscape: isLandscape)
            + KeyboardLayout.rootVerticalPadding)
        return edges + fieldHeight(isRegular: isRegular, isLandscape: isLandscape)
            + trayHeight(size: size, isRegular: isRegular, isLandscape: isLandscape)
            + letterAreaHeight(isRegular: isRegular, isLandscape: isLandscape)
            + bottomKeyHeight(isRegular: isRegular, isLandscape: isLandscape)
            + spacing * 3
    }
}
