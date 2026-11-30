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

    @Test("the compact result tray gives the key rows room")
    func whenTotalled_thenBounded() {
        let small = KeyboardSearchMetrics.totalHeight(size: .small, isRegular: false, isLandscape: false)
        let large = KeyboardSearchMetrics.totalHeight(size: .large, isRegular: false, isLandscape: false)
        #expect(large > small)
        #expect(small >= 284)
        #expect(large <= 350)
        #expect(KeyboardSearchMetrics.totalHeight(size: .large, isRegular: false, isLandscape: true) <= 300)
        #expect(
            KeyboardLayout.totalHeight(size: .medium, isRegular: false, isLandscape: false, isSearching: true)
                == KeyboardSearchMetrics.totalHeight(size: .medium, isRegular: false, isLandscape: false)
        )
        #expect(small <= 330)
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
