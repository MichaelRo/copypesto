// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import Testing
@testable import Pesto

@Suite("StatusItemGlyph")
@MainActor
struct StatusItemGlyphTests {
    private nonisolated static let names = [
        StatusItemGlyph.standing, StatusItemGlyph.hidden, StatusItemGlyph.locked, StatusItemGlyph.paused,
        "MenuBarIconCapture1", "MenuBarIconCapture2", "MenuBarIconCapture3"
    ]

    @Test("every menu bar image is 18 pt square, a template, with an 18 px and a 36 px picture", arguments: names)
    func whenImageIsLoaded_thenItIsEighteenPoints(name: String) throws {
        let image = try #require(StatusItemGlyph.image(named: name, fallbackSymbol: "circle", description: name))
        #expect(image.size == NSSize(width: 18, height: 18))
        #expect(image.isTemplate)
        let widths = Set(image.representations.map(\.pixelsWide))
        #expect(widths == [18, 36], "\(name) is not drawn for 1x and 2x")
    }

    @Test("each capture frame has a name, and the resting image has none")
    func whenFramesAreNamed_thenOnlyRestHasNoImage() {
        #expect(StatusItemGlyph.captureName(for: .rising) == "MenuBarIconCapture1")
        #expect(StatusItemGlyph.captureName(for: .peak) == "MenuBarIconCapture2")
        #expect(StatusItemGlyph.captureName(for: .settling) == "MenuBarIconCapture3")
        #expect(StatusItemGlyph.captureName(for: .rest) == nil)
    }
}
