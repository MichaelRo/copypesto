// SPDX-License-Identifier: MIT
import Testing
@testable import PestoCore

@Suite("Natural reading direction from text content (UX 21)")
struct TextDirectionTests {
    @Test("Hebrew and Arabic paragraphs resolve to right-to-left")
    func whenHebrewOrArabic_thenRightToLeft() {
        #expect(TextDirection.natural(of: "שלום עולם") == .rightToLeft)
        #expect(TextDirection.natural(of: "مرحبا بالعالم") == .rightToLeft)
        #expect(TextDirection.natural(of: "שלום Hello") == .rightToLeft)
    }

    @Test("leading digits, punctuation, and emoji are skipped to inspect the first strong letter")
    func whenLeadingNeutralCharactersBeforeRTL_thenRightToLeft() {
        #expect(TextDirection.natural(of: "123 שלום") == .rightToLeft)
        #expect(TextDirection.natural(of: "\"שלום\" — בדיקה") == .rightToLeft)
        #expect(TextDirection.natural(of: "✓ בדיקה") == .rightToLeft)
    }

    @Test("Latin resolves to left-to-right, and empty or neutral-only strings return nil to inherit layout direction")
    func whenLatinOrNeutral_thenLeftToRightOrNil() {
        #expect(TextDirection.natural(of: "Hello world") == .leftToRight)
        #expect(TextDirection.natural(of: "Hello שלום") == .leftToRight)
        #expect(TextDirection.natural(of: "") == nil)
        #expect(TextDirection.natural(of: "12345 !@#") == nil)
        #expect(TextDirection.natural(of: "٠١٢٣ Hello") == .leftToRight)
    }

    @Test("code, URL, and color clips always resolve left-to-right even with RTL text")
    func whenCodeURLOrColor_thenAlwaysLeftToRight() {
        #expect(TextDirection.forClip(type: .code, text: "// שלום עולם") == .leftToRight)
        #expect(TextDirection.forClip(type: .url, text: "https://example.com/שלום") == .leftToRight)
        #expect(TextDirection.forClip(type: .color, text: "#2F7A49") == .leftToRight)
        #expect(TextDirection.forClip(type: .text, text: "שלום עולם") == .rightToLeft)
        #expect(TextDirection.forClip(type: .text, text: "English on Hebrew Mac") == .leftToRight)
        #expect(TextDirection.forClip(type: .text, text: "12345") == nil)
    }
}
