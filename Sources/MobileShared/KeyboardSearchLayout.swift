// SPDX-License-Identifier: MIT
import CoreGraphics
#if canImport(PestoExtensionCore)
import PestoExtensionCore
#else
import PestoCore
#endif

/// How the search page fills the keyboard's own height (ADR 0022): the field, the matches, three letter rows and the
/// bottom row. The keys take what the field and the matches leave, up to the system keyboard's key height; the matches
/// are Pesto cards where they fit beside keys that size, a strip of pills where a strip does, and otherwise share the
/// field's row, as the system's suggestions share the predictive bar.
public struct KeyboardSearchLayout: Equatable {
    public enum Matches: Equatable {
        case cards
        case strip
        case inline
    }

    public let matches: Matches
    public let fieldHeight: CGFloat
    /// The cards' or the strip's row; zero when the matches share the field's row.
    public let trayHeight: CGFloat
    public let keyHeight: CGFloat
    public let rowGap: CGFloat
    public let sectionGap: CGFloat

    public init(
        matches: Matches,
        fieldHeight: CGFloat,
        trayHeight: CGFloat,
        keyHeight: CGFloat,
        rowGap: CGFloat,
        sectionGap: CGFloat
    ) {
        self.matches = matches
        self.fieldHeight = fieldHeight
        self.trayHeight = trayHeight
        self.keyHeight = keyHeight
        self.rowGap = rowGap
        self.sectionGap = sectionGap
    }

    public var letterAreaHeight: CGFloat {
        keyHeight * 3 + rowGap * 2
    }

    /// The least height the page draws in; what the keyboard has beyond it goes to the matches' row.
    public var contentHeight: CGFloat {
        let tray = matches == .inline ? 0 : trayHeight + sectionGap
        return fieldHeight + tray + sectionGap + letterAreaHeight + rowGap + keyHeight
    }

    public static func fitting(
        size: KeyboardSize, isRegular: Bool, isLandscape: Bool, extraTopHeight: CGFloat = 0
    )
    -> KeyboardSearchLayout {
        let height = KeyboardLayout.totalHeight(
            size: size, isRegular: isRegular, isLandscape: isLandscape, isFillingSnippet: false
        )
        return fitting(
            content: max(0, height - 2 * KeyboardLayout.rootVerticalPadding - extraTopHeight),
            card: KeyboardSearchMetrics.resultCard(size: size, isRegular: isRegular),
            geometry: Geometry(isRegular: isRegular, isLandscape: isLandscape)
        )
    }

    private static func fitting(content: CGFloat, card: CGSize, geometry: Geometry) -> KeyboardSearchLayout {
        let field = geometry.fieldHeight
        let gap = geometry.sectionGap
        func keys(tray: CGFloat, rowGap: CGFloat) -> CGFloat {
            let sections = tray > 0 ? tray + gap * 2 : gap
            return ((content - field - sections - rowGap * 3) / 4).rounded(.down)
        }
        func layout(_ matches: Matches, tray: CGFloat, keyHeight: CGFloat, rowGap: CGFloat) -> KeyboardSearchLayout {
            KeyboardSearchLayout(
                matches: matches, fieldHeight: field, trayHeight: tray,
                keyHeight: min(keyHeight, geometry.nativeKeyHeight), rowGap: rowGap, sectionGap: gap
            )
        }
        if !geometry.isLandscape {
            let tray = card.height + 8
            let cardKeys = keys(tray: tray, rowGap: geometry.rowGap)
            if cardKeys >= geometry.leastKeyHeightBesideCards {
                return layout(.cards, tray: tray, keyHeight: cardKeys, rowGap: geometry.rowGap)
            }
        }
        let stripKeys = keys(tray: geometry.stripHeight, rowGap: geometry.rowGap)
        if stripKeys >= geometry.leastKeyHeightBesideStrip {
            return layout(.strip, tray: geometry.stripHeight, keyHeight: stripKeys, rowGap: geometry.rowGap)
        }
        if !geometry.isRegular, !geometry.isLandscape {
            let compactField: CGFloat = 30
            let compactGap: CGFloat = 4
            let compactTray: CGFloat = 48
            let compactRowGap: CGFloat = 5
            let compactKeys = ((content - compactField - (compactTray + compactGap * 2) - compactRowGap * 3) / 4)
                .rounded(.down)
            if compactKeys >= 35 {
                return KeyboardSearchLayout(
                    matches: .strip,
                    fieldHeight: compactField,
                    trayHeight: compactTray,
                    keyHeight: min(compactKeys, geometry.nativeKeyHeight),
                    rowGap: compactRowGap,
                    sectionGap: compactGap
                )
            }
        }
        let roomy = keys(tray: 0, rowGap: geometry.rowGap)
        if roomy >= geometry.nativeKeyHeight {
            return layout(.inline, tray: 0, keyHeight: roomy, rowGap: geometry.rowGap)
        }
        // Short keyboards (Small, landscape) keep a little more of each key by closing the rows up.
        let tight = min(geometry.rowGap, 6)
        return layout(.inline, tray: 0, keyHeight: max(keys(tray: 0, rowGap: tight), 20), rowGap: tight)
    }

    private struct Geometry {
        let isRegular: Bool
        let isLandscape: Bool

        var fieldHeight: CGFloat {
            KeyboardSearchMetrics.fieldHeight(isRegular: isRegular, isLandscape: isLandscape)
        }

        var stripHeight: CGFloat {
            isRegular ? 36 : isLandscape ? 30 : 34
        }

        var nativeKeyHeight: CGFloat {
            KeyboardSearchMetrics.bottomKeyHeight(isRegular: isRegular, isLandscape: isLandscape)
        }

        var rowGap: CGFloat {
            KeyboardSearchMetrics.rowGap(isRegular: isRegular, isLandscape: isLandscape)
        }

        var sectionGap: CGFloat {
            isRegular ? 8 : isLandscape ? 5 : 6
        }

        var leastKeyHeightBesideCards: CGFloat {
            isRegular ? 46 : 38
        }

        var leastKeyHeightBesideStrip: CGFloat {
            isRegular ? 44 : isLandscape ? 32 : 40
        }
    }
}
