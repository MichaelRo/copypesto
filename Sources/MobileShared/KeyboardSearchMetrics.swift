// SPDX-License-Identifier: MIT
import CoreGraphics
import PestoCore

/// The search page's fixed measures: iOS key metrics, the field and the result cards. `KeyboardSearchLayout` fits them
/// into the keyboard's height, so a four-row script (Thai) gets shorter keys instead of a taller keyboard.
enum KeyboardSearchMetrics {
    static func resultCard(size: KeyboardSize, isRegular: Bool) -> CGSize {
        if isRegular { return CGSize(width: 160, height: (size == .small || size == .system) ? 80 : 92) }
        return switch size {
        case .small, .system: CGSize(width: 144, height: 68)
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
}
