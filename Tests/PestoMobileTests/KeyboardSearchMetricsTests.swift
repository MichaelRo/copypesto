// SPDX-License-Identifier: MIT
import CoreGraphics
import PestoMobileUI
import Testing
@testable import PestoCore

@Suite("How big the keyboard's search page is")
struct KeyboardSearchMetricsTests {
    @Test("the snippet page's answer tray is one card row, and the page is taller than the search page")
    func whenSized_thenTheSnippetPageIsTallerThanSearch() {
        for size in KeyboardSize.allCases {
            for (regular, landscape) in [(false, false), (true, false), (false, true)] {
                let card = KeyboardSnippetPageMetrics.landscapeAdjusted(
                    KeyboardSearchMetrics.resultCard(size: size, isRegular: regular), isLandscape: landscape
                )
                #expect(KeyboardSnippetPageMetrics.trayHeight(
                    size: size, isRegular: regular, isLandscape: landscape
                ) == card.height + 8)
                let search = KeyboardSearchLayout.fitting(size: size, isRegular: regular, isLandscape: landscape)
                let snippet = KeyboardSnippetPageMetrics.height(size: size, isRegular: regular, isLandscape: landscape)
                #expect(snippet > search.contentHeight, "\(size) \(regular) \(landscape)")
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

    @Test("the keyboard's height does not change when the search page opens, types or closes, at any size")
    @MainActor
    func whenSearchOpens_thenTheKeyboardHeightIsTheConfiguredOne() {
        for size in KeyboardSize.allCases {
            for geometry in Self.geometries {
                let model = KeyboardModel()
                model.keyboardSize = size
                func height() -> CGFloat {
                    model.keyboardHeight(isRegular: geometry.regular, isLandscape: geometry.landscape)
                }
                let shelf = height()
                model.openSearch()
                #expect(height() == shelf, "\(size) \(geometry) open")
                model.typeInSearch("basil")
                #expect(height() == shelf, "\(size) \(geometry) typed")
                model.finishSearch()
                #expect(height() == shelf, "\(size) \(geometry) done")
                model.isFillingSnippet = true
                #expect(height() > shelf, "the snippet page, with its own letters, is the one taller page")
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
                let native = KeyboardSearchMetrics.bottomKeyHeight(
                    isRegular: geometry.regular, isLandscape: geometry.landscape
                )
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
        #expect(matches(.system) == .strip)
        #expect(matches(.small) == .inline)
        for size in KeyboardSize.allCases {
            #expect(matches(size, landscape: true) != .cards, "no room for cards sideways")
        }
        #expect(matches(.system, regular: true) == .strip)
        let systemPortrait = KeyboardSearchLayout.fitting(size: .system, isRegular: false, isLandscape: false)
        #expect(systemPortrait.fieldHeight == 30)
        #expect(systemPortrait.trayHeight == 48)
        #expect(systemPortrait.keyHeight == 36)
        let systemTotal = KeyboardLayout.totalHeight(
            size: .system, isRegular: false, isLandscape: false, isFillingSnippet: false
        )
        let smallTotal = KeyboardLayout.totalHeight(
            size: .small, isRegular: false, isLandscape: false, isFillingSnippet: false
        )
        #expect(systemTotal == 260)
        #expect(smallTotal == 174)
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

    @Test("CardMetrics classifies short, narrow, and roomy cards and scales row budgets monotonically")
    func whenCardSizeVariesAcrossDevices_thenShortNarrowAndRowBudgetScaleCleanly() {
        let searchTray = CardMetrics(width: 144, height: 68, typeSize: .large)
        let smallKeyboard = CardMetrics(width: 140, height: 78, typeSize: .large)
        let defaultKeyboard = CardMetrics(width: 144, height: 79, typeSize: .large)
        let largeKeyboard = CardMetrics(width: 176, height: 112, typeSize: .large)
        let iPadSplit = CardMetrics(width: 148, typeSize: .large)
        let iPhoneLibrary = CardMetrics(width: 171, typeSize: .large)
        let iPadLarge = CardMetrics(width: 280, typeSize: .large)

        #expect(searchTray.isShortCard)
        #expect(smallKeyboard.isShortCard)
        #expect(defaultKeyboard.isShortCard)
        #expect(!largeKeyboard.isShortCard)
        #expect(!iPhoneLibrary.isShortCard)

        #expect(smallKeyboard.isNarrowCard)
        #expect(iPadSplit.isNarrowCard)
        #expect(!iPhoneLibrary.isNarrowCard)
        #expect(!iPadLarge.isNarrowCard)

        #expect(smallKeyboard.rowBudget(rowHeight: 16) <= iPhoneLibrary.rowBudget(rowHeight: 16))
        #expect(iPhoneLibrary.rowBudget(rowHeight: 16) < iPadLarge.rowBudget(rowHeight: 16))
        #expect(iPhoneLibrary.rowBudget(rowHeight: 16, hasTitle: true) <= iPhoneLibrary.rowBudget(rowHeight: 16))
        #expect(searchTray.rowBudget(rowHeight: 40, reserve: 100) == 1)
    }
}
