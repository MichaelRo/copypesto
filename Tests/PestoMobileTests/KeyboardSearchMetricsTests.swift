// SPDX-License-Identifier: MIT
import CoreGraphics
import Testing
@testable import PestoCore

@Suite("How big the keyboard's search page is")
struct KeyboardSearchMetricsTests {
    @Test("results stay in a single row in every layout")
    func whenSized_thenResultsStayInOneRow() {
        for size in KeyboardSize.allCases {
            for (regular, landscape) in [(false, false), (true, false), (false, true)] {
                let card = KeyboardSearchMetrics.landscapeAdjusted(
                    KeyboardSearchMetrics.resultCard(size: size, isRegular: regular), isLandscape: landscape
                )
                #expect(KeyboardSearchMetrics.trayHeight(
                    size: size, isRegular: regular, isLandscape: landscape
                ) == card.height + 8)
            }
        }
    }

    @Test("result cards are never smaller than 140 by 64, and iPad's are larger")
    func whenSized_thenCardsStayReadable() {
        for size in KeyboardSize.allCases {
            let card = KeyboardSearchMetrics.resultCard(size: size, isRegular: false)
            #expect(card.width >= 140 && card.height >= 64)
            #expect(KeyboardSearchMetrics.resultCard(size: size, isRegular: true).height > card.height)
        }
    }

    @Test("keys are iOS's height, and a four-row script fits the same letter area")
    func whenKeys_thenSystemMetrics() {
        #expect(KeyboardSearchMetrics.keyHeight(rowCount: 3, isRegular: false, isLandscape: false) == 42)
        #expect(KeyboardSearchMetrics.keyHeight(rowCount: 3, isRegular: true, isLandscape: false) == 52)
        let four = KeyboardSearchMetrics.keyHeight(rowCount: 4, isRegular: false, isLandscape: false)
        let area = KeyboardSearchMetrics.letterAreaHeight(isRegular: false, isLandscape: false)
        let gap = KeyboardSearchMetrics.rowGap(isRegular: false, isLandscape: false)
        #expect(four * 4 + gap * 3 <= area + 0.5)
        #expect(four >= 28)
    }

    private static let geometries: [(regular: Bool, landscape: Bool)] = [
        (false, false), (false, true), (true, false), (true, true)
    ]

    @Test("the search page keeps the keyboard's own height at every size, upright and sideways, iPhone and iPad")
    @MainActor
    func whenSearchOpens_thenTheHeightIsTheConfiguredOne() {
        for size in KeyboardSize.allCases {
            for geometry in Self.geometries {
                let model = KeyboardModel()
                model.keyboardSize = size
                let shelf = KeyboardLayout.totalHeight(
                    size: size, isRegular: geometry.regular, isLandscape: geometry.landscape,
                    isFillingSnippet: model.isFillingSnippet
                )
                model.openSearch()
                model.typeInSearch("basil")
                let searching = KeyboardLayout.totalHeight(
                    size: size, isRegular: geometry.regular, isLandscape: geometry.landscape,
                    isFillingSnippet: model.isFillingSnippet
                )
                #expect(searching == shelf, "\(size) \(geometry)")
            }
        }
    }

    @Test("the field, matches and four key rows fit inside that height, keys never taller than the system's")
    func whenLaidOut_thenThePageFitsTheKeyboard() {
        for size in KeyboardSize.allCases {
            for geometry in Self.geometries {
                let height = KeyboardLayout.totalHeight(
                    size: size, isRegular: geometry.regular, isLandscape: geometry.landscape, isFillingSnippet: false
                )
                let layout = KeyboardSearchLayout.fitting(
                    size: size, isRegular: geometry.regular, isLandscape: geometry.landscape
                )
                let native: CGFloat = geometry.regular ? 52 : geometry.landscape ? 34 : 42
                #expect(layout.contentHeight + 2 * KeyboardLayout.rootVerticalPadding <= height, "\(size) \(geometry)")
                #expect(layout.keyHeight <= native, "\(size) \(geometry)")
                #expect(layout.keyHeight >= 24, "\(size) \(geometry)")
            }
        }
    }

    @Test("cards show where they fit beside full keys, a strip where it does, else the matches share the field's row")
    func whenRoomVaries_thenTheMatchesAdapt() {
        func matches(_ size: KeyboardSize, regular: Bool = false, landscape: Bool = false)
            -> KeyboardSearchLayout.Matches
        {
            KeyboardSearchLayout.fitting(size: size, isRegular: regular, isLandscape: landscape).matches
        }
        #expect(matches(.large) == .cards)
        #expect(matches(.medium) == .strip)
        #expect(matches(.system) == .inline)
        #expect(matches(.small) == .inline)
        for size in KeyboardSize.allCases {
            #expect(matches(size, landscape: true) != .cards, "no room for cards sideways")
        }
        #expect(matches(.system, regular: true) == .strip)
        #expect(KeyboardSearchLayout.fitting(size: .system, isRegular: false, isLandscape: false).keyHeight == 42)
    }

    @Test("CardMetrics uses compact search insets only at or below 74 pt, leaving regular shelf cards untouched")
    func whenCardMetricsMeasuresCompactCards_thenBodyHeightMatchesTightenedInsets() {
        let searchCard = CardMetrics(width: 144, height: 68, typeSize: .large)
        let shelfCard = CardMetrics(width: 144, height: 79, typeSize: .large)
        #expect(searchCard.isSearchCompact)
        #expect(searchCard.verticalInset == 6)
        #expect(searchCard.effectiveFootGap == 2)
        #expect(searchCard.effectiveTitleGap == 1)
        #expect(searchCard.bodyHeight(hasTitle: true) > 16)
        #expect(!shelfCard.isSearchCompact)
        #expect(shelfCard.verticalInset == CardMetrics.compactInset)
    }
}
