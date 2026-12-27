// SPDX-License-Identifier: MIT
import Foundation

/// Natural reading direction of user text, inferred from the first strong directional Unicode scalar.
public enum TextDirection: Equatable, Sendable {
    case leftToRight
    case rightToLeft

    /// Returns `.rightToLeft` when the first strong directional scalar is in a Hebrew, Arabic, Syriac, Thaana, NKo,
    /// Samaritan, Mandaic, or RTL presentation-form block; `.leftToRight` for any other strong alphabetic character;
    /// `nil` when the string holds only digits, punctuation, or symbols.
    public static func natural(of text: String) -> TextDirection? {
        for scalar in text.unicodeScalars {
            guard scalar.properties.isAlphabetic else { continue }
            return isStrongRTL(scalar.value) ? .rightToLeft : .leftToRight
        }
        return nil
    }

    private static func isStrongRTL(_ value: UInt32) -> Bool {
        switch value {
        case 0x0590...0x08FF, 0xFB1D...0xFDFF, 0xFE70...0xFEFF:
            true
        default:
            false
        }
    }
}
