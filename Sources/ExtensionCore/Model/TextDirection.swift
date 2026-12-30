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

    /// Direction for a clip body: code, links, and color literals always flow left-to-right even on RTL-configured
    /// devices; other text follows its first strong letter (returning `nil` for punctuation/digits so the view
    /// inherits the system direction).
    public static func forClip(type: ClipboardType, text: String) -> TextDirection? {
        switch type {
        case .code, .url, .color:
            .leftToRight
        case .text, .image, .file:
            natural(of: text)
        }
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
