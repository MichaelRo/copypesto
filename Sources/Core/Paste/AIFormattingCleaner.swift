// SPDX-License-Identifier: MIT
import Foundation

/// Clean AI Formatting: typographic punctuation and invisible characters that chat models and word processors leave in
/// text become what a keyboard types. Joiners and direction marks that another script or an emoji needs are kept.
public enum AIFormattingCleaner {
    public static func cleaned(_ text: String) -> String {
        var result = String()
        result.reserveCapacity(text.utf8.count)
        for character in text {
            result.append(contentsOf: replacement(for: character))
        }
        return replacingDashes(in: result)
    }

    private static let doubleQuotes: Set<Unicode.Scalar> = ["\u{201C}", "\u{201D}", "\u{201E}", "\u{201F}", "\u{2033}"]
    private static let singleQuotes: Set<Unicode.Scalar> = ["\u{2018}", "\u{2019}", "\u{201A}", "\u{201B}", "\u{2032}"]
    private static let oddSpaces: Set<Unicode.Scalar> = ["\u{00A0}", "\u{202F}", "\u{2009}", "\u{2007}"]
    private static let invisible: Set<Unicode.Scalar> = ["\u{200B}", "\u{2060}", "\u{FEFF}", "\u{00AD}"]
    private static let joiners: Set<Unicode.Scalar> = ["\u{200C}", "\u{200D}"]

    private static func replacement(for character: Character) -> String {
        let scalars = character.unicodeScalars
        // A joiner belongs to the grapheme before it; it is noise only when that grapheme is plain ASCII. In an emoji
        // sequence or a Persian or Indic word it is part of the text.
        let baseIsASCII = scalars.first.map(\.isASCII) ?? false
        var output = String.UnicodeScalarView()
        for scalar in scalars {
            if invisible.contains(scalar) || (baseIsASCII && joiners.contains(scalar)) { continue }
            if doubleQuotes.contains(scalar) {
                output.append("\"")
            } else if singleQuotes.contains(scalar) {
                output.append("'")
            } else if oddSpaces.contains(scalar) {
                output.append(" ")
            } else if scalar == "\u{2026}" {
                output.append(contentsOf: "...".unicodeScalars)
            } else {
                output.append(scalar)
            }
        }
        return String(output)
    }

    private static func replacingDashes(in text: String) -> String {
        guard text.contains(where: { $0 == "\u{2014}" || $0 == "\u{2015}" || $0 == "\u{2013}" }) else { return text }
        let digitRange = text.replacingOccurrences(
            of: "(?<=\\d)\u{2013}(?=\\d)", with: "-", options: .regularExpression
        )
        let lineStart = digitRange.replacingOccurrences(
            of: "(?m)^[ \\t]*[\u{2014}\u{2015}][ \\t]*", with: "- ", options: .regularExpression
        )
        let lineEnd = lineStart.replacingOccurrences(
            of: "(?m)[ \\t]*[\u{2014}\u{2015}\u{2013}][ \\t]*$", with: " -", options: .regularExpression
        )
        return lineEnd.replacingOccurrences(
            of: "[ \\t]*[\u{2014}\u{2015}\u{2013}][ \\t]*", with: " - ", options: .regularExpression
        )
    }
}
