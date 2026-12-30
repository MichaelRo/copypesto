// SPDX-License-Identifier: MIT
import CoreGraphics
#if canImport(PestoExtensionCore)
import PestoExtensionCore
#else
import PestoCore
#endif

/// The search page's fixed measures: iOS key metrics, the field and the result cards. `KeyboardSearchLayout` fits them
/// into the keyboard's height, so a four-row script (Thai) gets shorter keys instead of a taller keyboard.
public enum KeyboardSearchMetrics {
    public static func resultCard(size: KeyboardSize, isRegular: Bool) -> CGSize {
        if isRegular { return CGSize(width: 160, height: (size == .small || size == .system) ? 80 : 92) }
        return switch size {
        case .small, .system: CGSize(width: 144, height: 68)
        case .large: CGSize(width: 160, height: 74)
        }
    }

    public static func fieldHeight(isRegular: Bool, isLandscape: Bool) -> CGFloat {
        isRegular ? 40 : isLandscape ? 32 : 34
    }

    public static func rowGap(isRegular: Bool, isLandscape: Bool) -> CGFloat {
        isRegular ? 8 : isLandscape ? 6 : 8
    }

    public static func keyGap(isRegular: Bool) -> CGFloat {
        isRegular ? 8 : 6
    }

    public static func letterAreaHeight(isRegular: Bool, isLandscape: Bool) -> CGFloat {
        let key: CGFloat = isRegular ? 52 : isLandscape ? 34 : 42
        return key * 3 + rowGap(isRegular: isRegular, isLandscape: isLandscape) * 2
    }

    public static func keyHeight(rowCount: Int, isRegular: Bool, isLandscape: Bool) -> CGFloat {
        keyHeight(
            rowCount: rowCount,
            area: letterAreaHeight(isRegular: isRegular, isLandscape: isLandscape),
            rowGap: rowGap(isRegular: isRegular, isLandscape: isLandscape)
        )
    }

    /// A script with four rows (Thai) or the numbers fit the same area as three rows of letters.
    public static func keyHeight(rowCount: Int, area: CGFloat, rowGap: CGFloat) -> CGFloat {
        let rows = CGFloat(max(rowCount, 1))
        return ((area - rowGap * (rows - 1)) / rows).rounded(.down)
    }

    public static func bottomKeyHeight(isRegular: Bool, isLandscape: Bool) -> CGFloat {
        isRegular ? 52 : isLandscape ? 34 : 42
    }
}
