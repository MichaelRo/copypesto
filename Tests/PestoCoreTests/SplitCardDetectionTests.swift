// SPDX-License-Identifier: MIT
import Testing
@testable import PestoCore

@Suite("A card whose digit groups text recognition split across lines (ADR 0091)")
struct SplitCardDetectionTests {
    @Test("a card with each 4-digit group on its own line is found")
    func whenCardGroupsAreOnSeparateLines_thenDetectAnywhereFindsCreditCard() {
        let result = SensitiveContentDetector.detectAnywhere(in: "VISA\n4242\n4242\n4242\n4242\nJ SMITH 12/29")
        #expect(result?.category == .creditCard)
        #expect(result?.maskedPreview.hasSuffix("4242") == true)
        #expect(result?.maskedPreview.contains("4242 4242") == false)
    }

    @Test("a card with two groups per line is found")
    func whenCardGroupsSplitTwoPerLine_thenDetectAnywhereFindsCreditCard() {
        let result = SensitiveContentDetector
            .detectAnywhere(in: "Bank of Anywhere\n5555 5555\n5555 4444\nVALID THRU 01/30")
        #expect(result?.category == .creditCard)
        #expect(result?.maskedPreview.hasSuffix("4444") == true)
    }

    @Test("an American Express 4-6-5 number split over lines is found")
    func whenAmexGroupsSplit_4_6_5_thenDetectAnywhereFindsCreditCard() {
        let result = SensitiveContentDetector.detectAnywhere(in: "AMEX\n3782\n822463\n10005")
        #expect(result?.category == .creditCard)
        #expect(result?.maskedPreview.hasSuffix("0005") == true)
    }

    @Test("a 4-6-4 number split over lines is found")
    func whenGroupsAre_4_6_4_thenDetectAnywhereFindsCreditCard() {
        // 36 prefix (Diners), 14 digits, Luhn valid.
        let result = SensitiveContentDetector.detectAnywhere(in: "3600\n666633\n3344")
        #expect(result?.category == .creditCard)
    }

    @Test("four-digit years in a table are not a card")
    func whenFourDigitYearsInATable_thenNoCardFound() {
        let table = "Year\nRevenue\n2021\n2022\n2023\n2024\n2025\n2026\n2027\n2028\n"
        #expect(SensitiveContentDetector.detectAnywhere(in: table) == nil)
    }

    @Test("groups that fail Luhn are not a card")
    func whenSplitGroupsFailLuhn_thenNoCardFound() {
        #expect(SensitiveContentDetector.detectAnywhere(in: "4242\n4242\n4242\n4243") == nil)
    }

    @Test("digit groups separated by a word are not joined")
    func whenDigitGroupsAreSeparatedByAWord_thenNotJoined() {
        #expect(SensitiveContentDetector.detectAnywhere(in: "4242 4242\nand\n4242 4242") == nil)
        #expect(SensitiveContentDetector.detectAnywhere(in: "4242\n4242\nx4242\n4242") == nil)
    }

    @Test("a lookalike letter is not fixed into a digit")
    func whenGroupHoldsALetterO_thenNotJoined() {
        #expect(SensitiveContentDetector.detectAnywhere(in: "4242\n4242\n4242\n42O2") == nil)
    }
}
