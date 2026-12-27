// SPDX-License-Identifier: MIT
import Foundation

/// Display specimen for single emojis, 2–3 pure emoji clusters, and single non-emoji typographic symbols (`—`, `⌘`,
/// `≠`, `€`) with a cleaned Foundation Unicode name caption (C1). Pure O(n) display-only parser.
public enum GlyphSpecimen: Equatable, Sendable {
    /// 1 emoji (`64 pt`), 2 emojis (`44 pt`), or 3 emojis (`34 pt`).
    case emoji(String, count: Int)
    /// Single non-emoji symbol (`So`, `Sm`, `Sc`, or dash/punctuation glyph like `—`, `–`, `−`, `…`, `§`, `¶`) with a
    /// human-readable Title Case Unicode name caption (e.g. `"Em Dash"`, `"Place of Interest"`).
    case symbol(String, unicodeName: String?)

    public static let maxEmojiClusterCount = 3

    /// Recommended specimen point size (before card-width scaling).
    public var basePoints: Double {
        switch self {
        case let .emoji(_, count):
            switch count {
            case 1: 64
            case 2: 44
            default: 34
            }
        case .symbol:
            56
        }
    }

    public static func parse(_ raw: String) -> GlyphSpecimen? {
        guard raw.utf8.count <= 128 else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains(where: \.isNewline) else { return nil }

        let clusters = Array(trimmed)
        if clusters.count == 1 {
            let ch = clusters[0]
            if isEmojiCharacter(ch) {
                return .emoji(trimmed, count: 1)
            }
            if isSpecimenSymbol(ch) {
                return .symbol(trimmed, unicodeName: formattedUnicodeName(for: ch))
            }
            return nil
        }

        // Allow 2–3 pure emoji clusters (optionally separated by a single space each, e.g. "🔥 🙌").
        let nonSpace = clusters.filter { !$0.isWhitespace }
        guard (2...maxEmojiClusterCount).contains(nonSpace.count),
              nonSpace.allSatisfy(isEmojiCharacter) else
        {
            return nil
        }
        return .emoji(String(nonSpace), count: nonSpace.count)
    }

    static func isEmojiCharacter(_ character: Character) -> Bool {
        let scalars = character.unicodeScalars
        guard let first = scalars.first else { return false }
        if scalars.contains(where: \.properties.isEmojiPresentation) { return true }
        if first.properties.isEmoji, scalars.contains(where: { $0.value == 0xFE0F || $0.value == 0x20E3 }) {
            return true
        }
        return false
    }

    private static func isSpecimenSymbol(_ character: Character) -> Bool {
        guard let first = character.unicodeScalars.first else { return false }
        switch first.properties.generalCategory {
        case .otherSymbol, .mathSymbol, .currencySymbol, .dashPunctuation:
            // Exclude plain ASCII hyphen-minus '-' so a lone minus isn't confused with an em/en dash unless
            // typographic.
            return first.value != 0x002D
        default:
            // Include common typographic marks like ellipsis (…), section (§), pilcrow (¶), bullet (•).
            return first.value == 0x2026 || first.value == 0x00A7 || first.value == 0x00B6 || first.value == 0x2022
        }
    }

    private static func formattedUnicodeName(for character: Character) -> String? {
        let raw = String(character)
        guard let transformed = raw.applyingTransform(.toUnicodeName, reverse: false) else { return nil }
        // Foundation emits `\\N{EM DASH}` or `\\N{PLACE OF INTEREST SIGN}`.
        guard let open = transformed.range(of: "{"),
              let close = transformed.range(of: "}", range: open.upperBound..<transformed.endIndex) else
        {
            return nil
        }
        var name = String(transformed[open.upperBound..<close.lowerBound])
            .trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return nil }
        for suffix in [" SIGN", " SYMBOL"] where name.hasSuffix(suffix) && name.count > suffix.count + 2 {
            name = String(name.dropLast(suffix.count))
        }
        let minorWords: Set = ["of", "in", "on", "to", "with", "and", "or", "for", "at", "by", "from"]
        let words = name.lowercased().split(separator: " ").enumerated().map { index, word -> String in
            let text = String(word)
            if index > 0, minorWords.contains(text) { return text }
            return text.prefix(1).uppercased() + text.dropFirst()
        }
        let result = words.joined(separator: " ")
        return result.count <= 32 ? result : String(result.prefix(31)) + "\u{2026}"
    }
}
