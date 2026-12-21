// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import Pesto

@Suite("TagColor deterministic hue")
struct TagColorTests {
    @Test("tag hue matches 32-bit FNV-1a across ASCII, empty, and Unicode tags")
    func whenComputingTagHue_thenDeterministicFNV1a() {
        let samples: [(String, UInt32)] = [
            ("", 2_166_136_261),
            ("work", fnv1a("work")),
            ("pesto", fnv1a("pesto")),
            ("🌿", fnv1a("🌿"))
        ]
        for (tag, expectedHash) in samples {
            let expectedHue = Double(expectedHash & 0xFFFF) / 65_536.0
            #expect(TagColor.hue(for: tag) == expectedHue)
        }
        #expect(TagColor.hue(for: "work") == TagColor.hue(for: "work"))
        #expect(TagColor.hue(for: "work") != TagColor.hue(for: "home"))
    }

    private func fnv1a(_ text: String) -> UInt32 {
        text.utf8.reduce(UInt32(2_166_136_261)) { ($0 ^ UInt32($1)) &* 16_777_619 }
    }
}
