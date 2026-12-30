// SPDX-License-Identifier: MIT
import CoreGraphics
#if canImport(PestoExtensionCore)
import PestoExtensionCore
#else
import PestoCore
#endif

/// The snippet fill page's height. It has its own field, answers and letters, so unlike the search page it is taller
/// than the keyboard's chosen size (ADR 0022).
public enum KeyboardSnippetPageMetrics {
    public static func trayHeight(size: KeyboardSize, isRegular: Bool, isLandscape: Bool) -> CGFloat {
        let card = landscapeAdjusted(
            KeyboardSearchMetrics.resultCard(size: size, isRegular: isRegular), isLandscape: isLandscape
        )
        return card.height + 8
    }

    public static func landscapeAdjusted(_ card: CGSize, isLandscape: Bool) -> CGSize {
        isLandscape ? CGSize(width: 140, height: 64) : card
    }

    public static func height(size: KeyboardSize, isRegular: Bool, isLandscape: Bool) -> CGFloat {
        let spacing: CGFloat = isRegular ? 9 : 5
        let padding: CGFloat = isRegular ? 9 : 4
        let edges = 2 * (padding + KeyboardLayout.rootVerticalPadding)
        return edges + KeyboardSearchMetrics.fieldHeight(isRegular: isRegular, isLandscape: isLandscape)
            + trayHeight(size: size, isRegular: isRegular, isLandscape: isLandscape)
            + KeyboardSearchMetrics.letterAreaHeight(isRegular: isRegular, isLandscape: isLandscape)
            + KeyboardSearchMetrics.bottomKeyHeight(isRegular: isRegular, isLandscape: isLandscape)
            + spacing * 3
    }
}
