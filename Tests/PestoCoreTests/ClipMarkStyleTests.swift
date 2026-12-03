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

    @Test("the palette is ten colors in order with these exact light and dark values (ADR 0095)")
    func whenPaletteIsRead_thenItIsTheTenAgreed() {
        let expected: [(ClipMark, String, String)] = [
            (.red, "C90D23", "FF7979"), (.orange, "B85A00", "FFA14B"), (.yellow, "EEDA37", "F7E04F"),
            (.green, "317F04", "66D45C"), (.blue, "1A73D5", "5ABDF2"), (.purple, "852FBC", "C583F3"),
            (.pink, "CC2F7C", "FF8DC0"), (.teal, "0B7E7A", "4FD6C8"), (.brown, "7A4B22", "B98A62"),
            (.graphite, "4D535B", "A1A5AB")
        ]
        #expect(ClipMark.allCases == expected.map(\.0))
        for (mark, light, dark) in expected {
            #expect(ClipMarkStyle.hex(mark, dark: false) == light, "\(mark.rawValue) light")
            #expect(ClipMarkStyle.hex(mark, dark: true) == dark, "\(mark.rawValue) dark")
        }
        #expect(ClipMarkStyle.strokeHex == "6B5E00")
    }

    @Test("only light Yellow needs the stroke")
    func whenAFillIsTooLight_thenOnlyItGetsAStroke() {
        let stroked = ClipMark.allCases.filter { ClipMarkStyle.needsStroke($0, dark: false) }
        #expect(stroked == [.yellow])
        #expect(ClipMark.allCases.allSatisfy { !ClipMarkStyle.needsStroke($0, dark: true) })
    }

    @Test("each of the ten marks has its own shape for Differentiate Without Color, and an unknown mark has none")
    func whenShapesAreAssigned_thenEachIsDistinct() {
        let shapes = ClipMark.allCases.compactMap(ClipMarkStyle.shape)
        #expect(Set(shapes).count == 10)
        #expect(shapes == [.circle, .triangle, .square, .diamond, .hexagon, .star, .heart, .drop, .cross, .crescent])
        let future = ClipMark(rawValue: "ultraviolet")
        #expect(ClipMarkStyle.hex(future, dark: false) == nil)
        #expect(ClipMarkStyle.shape(future) == nil)
    }

    @Test("no mark, or one this version does not know, draws nothing")
    func whenThereIsNoKnownMark_thenNothingIsDrawn() {
        #expect(CardMarkDisplay(mark: nil, differentiateWithoutColor: false, increaseContrast: false) == nil)
        #expect(CardMarkDisplay(
            mark: ClipMark(rawValue: "ultraviolet"), differentiateWithoutColor: false, increaseContrast: false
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
