// SPDX-License-Identifier: MIT
import Testing
@testable import PestoCore

@Suite("Clip mark style")
struct ClipMarkStyleTests {
    /// What a mark can sit on: each theme's ground in that appearance (the card's fill is translucent over it), and
    /// the plain card fills of a light and a dark card.
    private func grounds(dark: Bool) -> [String] {
        AppTheme.allCases.map { $0.groundHex(dark: dark) } + (dark ? ["2B2F2A", "1F2320"] : ["FFFFFF"])
    }

    @Test("every mark reads at 3:1 on every ground, and light Yellow's stroke does where its fill cannot")
    func whenAMarkIsDrawn_thenItReadsOnEveryGround() throws {
        for dark in [false, true] {
            for mark in ClipMark.allCases {
                let fill = try #require(ClipMarkStyle.hex(mark, dark: dark))
                let edge = ClipMarkStyle.needsStroke(mark, dark: dark) ? ClipMarkStyle.strokeHex : fill
                for ground in grounds(dark: dark) {
                    let ratio = ContrastRatio.between(edge, ground)
                    #expect(ratio >= 3, "\(mark.rawValue) \(dark ? "dark" : "light") on \(ground): \(ratio)")
                }
            }
        }
    }

    @Test("only light Yellow needs the stroke")
    func whenAFillIsTooLight_thenOnlyItGetsAStroke() {
        let stroked = ClipMark.allCases.filter { ClipMarkStyle.needsStroke($0, dark: false) }
        #expect(stroked == [.yellow])
        #expect(ClipMark.allCases.allSatisfy { !ClipMarkStyle.needsStroke($0, dark: true) })
    }

    @Test("each mark has its own shape, and an unknown mark has neither color nor shape")
    func whenShapesAreAssigned_thenEachIsDistinct() {
        let shapes = ClipMark.allCases.compactMap(ClipMarkStyle.shape)
        #expect(Set(shapes).count == ClipMark.allCases.count)
        let teal = ClipMark(rawValue: "teal")
        #expect(ClipMarkStyle.hex(teal, dark: false) == nil)
        #expect(ClipMarkStyle.shape(teal) == nil)
    }

    @Test("no mark, or one this version does not know, draws nothing")
    func whenThereIsNoKnownMark_thenNothingIsDrawn() {
        #expect(CardMarkDisplay(mark: nil, differentiateWithoutColor: false, increaseContrast: false) == nil)
        #expect(CardMarkDisplay(
            mark: ClipMark(rawValue: "teal"), differentiateWithoutColor: false, increaseContrast: false
        ) == nil)
    }

    @Test("under Differentiate Without Color the dot is a shape and never gives way on a narrow card")
    func whenColorCannotBeTold_thenTheShapeStays() throws {
        let plain = try #require(CardMarkDisplay(mark: .red, differentiateWithoutColor: false, increaseContrast: false))
        let shaped = try #require(CardMarkDisplay(mark: .red, differentiateWithoutColor: true, increaseContrast: false))

        #expect(!plain.usesShape)
        #expect(plain.givesWayWhenNarrow)
        #expect(shaped.usesShape)
        #expect(!shaped.givesWayWhenNarrow)
    }

    @Test("Increase Contrast makes the tab and the dot larger")
    func whenContrastIsIncreased_thenTheMarkGrows() throws {
        let plain = try #require(CardMarkDisplay(
            mark: .blue,
            differentiateWithoutColor: false,
            increaseContrast: false
        ))
        let strong = try #require(CardMarkDisplay(
            mark: .blue,
            differentiateWithoutColor: false,
            increaseContrast: true
        ))

        #expect(strong.tabHeight > plain.tabHeight)
        #expect(strong.dotDiameter > plain.dotDiameter)
        #expect(plain.spoken == "marked blue")
    }
}
