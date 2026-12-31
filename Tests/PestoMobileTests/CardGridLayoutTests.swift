// SPDX-License-Identifier: MIT
import CoreGraphics
import Testing
@testable import PestoMobile

@Suite("How many cards a row holds and how much text a card shows")
struct CardGridLayoutTests {
    @Test("an iPhone shows two columns in portrait and three in landscape")
    func whenIPhone_thenTwoOrThreeColumns() {
        #expect(CardGridLayout.columnCount(width: 370, isAccessibilitySize: false) == 2)
        #expect(CardGridLayout.columnCount(width: 718, isAccessibilitySize: false) == 3)
    }

    @Test("a narrow width never drops below two columns, an iPad grid adds columns as it widens")
    func whenWidthChanges_thenColumnsFollow() {
        #expect(CardGridLayout.columnCount(width: 300, isAccessibilitySize: false) == 2)
        #expect(CardGridLayout.columnCount(width: 828, isAccessibilitySize: false) == 4)
        #expect(CardGridLayout.columnCount(width: 1140, isAccessibilitySize: false) == 5)
        #expect(CardGridLayout.columnCount(width: 0, isAccessibilitySize: false) == 2)
    }

    @Test("a grid as wide as a 375, 700 or 800 point window, less its margins, holds two, three and three columns")
    func whenAFoldableIsResized_thenColumnsFollow() {
        let row = { (window: CGFloat) in window - CardGridLayout.margin * 2 }
        #expect(CardGridLayout.columnCount(width: row(375), isAccessibilitySize: false) == 2)
        #expect(CardGridLayout.columnCount(width: row(700), isAccessibilitySize: false) == 3)
        #expect(CardGridLayout.columnCount(width: row(800), isAccessibilitySize: false) == 3)
        #expect(CardGridLayout.columnCount(width: row(828), isAccessibilitySize: false) == 4)
    }

    @Test("an accessibility text size gives one column at any width")
    func whenAccessibilitySize_thenOneColumn() {
        #expect(CardGridLayout.columnCount(width: 370, isAccessibilitySize: true) == 1)
        #expect(CardGridLayout.columnCount(width: 1140, isAccessibilitySize: true) == 1)
    }

    @Test("cards share the width after the gaps, and keep the Mac card's 10 by 9 shape")
    func whenSized_thenCardsFillTheRow() {
        let width = CardGridLayout.cardWidth(rowWidth: 370, columns: 2)
        #expect(width == 179)
        #expect(abs(CardGridLayout.cardHeight(forWidth: 200) - 180) < 0.001)
    }

    @Test("a narrow accessibility card leaves room for three preview lines, a title, and the footer")
    func whenACompactLibraryUsesAccessibilityText_thenCardsUseLessVerticalSpace() throws {
        let width: CGFloat = 343
        let height = try #require(CardMetrics.compactLibraryHeight(width: width, typeSize: .accessibility3))
        let metrics = CardMetrics(width: width, height: height, typeSize: .accessibility3)
        #expect(height < CardGridLayout.cardHeight(forWidth: width))
        #expect(metrics.lines(.callout, hasTitle: true) >= 3)
        #expect(CardMetrics.compactLibraryHeight(width: width, typeSize: .large) == nil)
        let padHeight = try #require(CardMetrics.compactLibraryHeight(width: 600, typeSize: .accessibility3))
        #expect(padHeight < CardGridLayout.cardHeight(forWidth: 600))
    }

    @Test("a card shows as many whole lines as fit, and at least one")
    func whenTextIsLaidOut_thenOnlyWholeLinesShow() {
        #expect(CardGridLayout.lineLimit(height: 100, lineHeight: 20) == 5)
        #expect(CardGridLayout.lineLimit(height: 99, lineHeight: 20) == 4)
        #expect(CardGridLayout.lineLimit(height: 5, lineHeight: 20) == 1)
        #expect(CardGridLayout.lineLimit(height: 100, lineHeight: 0) == 1)
    }
}
