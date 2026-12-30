// SPDX-License-Identifier: MIT
import PestoMobileUI
import SwiftUI
import Testing
import UIKit
@testable import PestoCore

extension KeyboardRenderingTests {
    @Test("the keyboard has one height, so its text stops growing at the first accessibility size")
    func whenTheTextIsLargest_thenTheKeyboardStillFits() async throws {
        let ready = try #require(Self.menus.last?.1)
        for search in [nil, "ba"] {
            func pixels(_ size: UIContentSizeCategory) async throws -> Data {
                let image = try await render(
                    ready, width: 402, regular: false, dark: false, search: search, textSize: size
                )
                RenderedImage.saveForReview(image, to: Self.output.appendingPathComponent(
                    "text-\(search ?? "shelf")-\(size.rawValue).png"
                ))
                return try RenderedImage.pixels(image)
            }
            let largest = try await pixels(.accessibilityExtraExtraExtraLarge)
            #expect(try await largest == pixels(.accessibilityMedium), "search: \(search ?? "none")")
            #expect(try await largest != pixels(.large))
        }
    }

    @Test("the matches start again at the newest when the letters change direction")
    func whenTheLettersTurnRightToLeft_thenTheRowStartsAgain() {
        #expect(KeyboardSearchPage.rowIdentity(search: nil, isRTL: false)
            != KeyboardSearchPage.rowIdentity(search: nil, isRTL: true))
        #expect(KeyboardSearchPage.rowIdentity(search: "a", isRTL: false)
            != KeyboardSearchPage.rowIdentity(search: "b", isRTL: false))
    }
}
