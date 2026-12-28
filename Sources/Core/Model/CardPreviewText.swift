// SPDX-License-Identifier: MIT

/// What a text card draws of a clip, and what its footer says about the lines. Display only: the stored clip, the
/// search text and what a paste writes are never touched.
public enum CardPreviewText {
    /// How much of a clip's text is kept as its preview.
    public static let previewLength = 500

    /// The preview with every Unicode line break as `\n`, bidi overrides stripped, no blank lines or indent at the
    /// start, no whitespace at the end, at most one blank line in a row, and long horizontal whitespace runs compacted.
    public static func display(_ text: String) -> String {
        let sanitized = DisplayTextSanitizer.stripBidiOverrides(text)
        var lines: [String] = []
        var current = ""
        func endLine() {
            lines.append(
                current.allSatisfy(\.isWhitespace)
                    ? ""
                    : DisplayTextSanitizer.compactHorizontalWhitespace(current)
            )
            current = ""
        }
        for character in sanitized {
            if character.isNewline { endLine() } else { current.append(character) }
        }
        endLine()

        var shown: [String] = []
        for line in lines {
            if line.isEmpty {
                if shown.isEmpty || shown.last?.isEmpty == true { continue }
            } else if shown.isEmpty {
                shown.append(String(line.drop(while: \.isWhitespace)))
                continue
            }
            shown.append(line)
        }
        while shown.last?.isEmpty == true {
            shown.removeLast()
        }
        guard var last = shown.popLast() else { return "" }
        while last.last?.isWhitespace == true {
            last.removeLast()
        }
        shown.append(last)
        return shown.joined(separator: "\n")
    }

    /// True when the trimmed text is exactly one emoji or symbol (general category So, Sm or Sc), which a card draws
    /// large and centered.
    public static func isSingleGlyph(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count == 1, let character = trimmed.first else { return false }
        let scalars = character.unicodeScalars
        guard let first = scalars.first else { return false }
        if scalars.contains(where: \.properties.isEmojiPresentation) { return true }
        if first.properties.isEmoji, scalars.contains(where: { $0.value == 0xFE0F || $0.value == 0x20E3 }) {
            return true
        }
        switch first.properties.generalCategory {
        case .otherSymbol, .mathSymbol, .currencySymbol: return true
        default: return false
        }
    }

    /// The runs of text between blank lines, from the compacted preview.
    public static func paragraphs(_ text: String) -> [String] {
        let shown = display(text)
        guard !shown.isEmpty else { return [] }
        return shown.components(separatedBy: "\n\n")
    }

    /// The number of lines for the footer, or nil: only when the clip has more than one line and the whole of it is in
    /// the preview, because a count of the first 500 characters of a longer clip would be wrong.
    public static func footerLineCount(of preview: String, textLength: Int) -> Int? {
        let wholeTextIsShown = textLength > 0 ? textLength <= previewLength : preview.count < previewLength
        guard wholeTextIsShown else { return nil }
        let count = TextLines.count(in: preview)
        return count > 1 ? count : nil
    }

    private static let breakDelimiters: Set<Character> = ["@", ".", "_", "-", "+", "/"]

    /// Inserts zero-width break opportunities (`U+200B`) after `@`, `.`, `_`, `-`, `+`, and `/` inside long unbroken
    /// tokens (such as email addresses) so cards wrap at natural delimiters instead of mid-word (UX 18). Display only.
    public static func withBreakOpportunities(_ text: String) -> String {
        guard text.count >= 12, text.contains(where: { breakDelimiters.contains($0) }) else { return text }
        var result = ""
        result.reserveCapacity(text.count + 8)
        var tokenStart = text.startIndex
        func flushToken(upTo end: String.Index) {
            let token = text[tokenStart..<end]
            guard token.count >= 12, token.contains(where: { breakDelimiters.contains($0) }),
                  !token.contains("{{") else
            {
                result.append(contentsOf: token)
                return
            }
            var idx = token.startIndex
            while idx < token.endIndex {
                let ch = token[idx]
                result.append(ch)
                let next = token.index(after: idx)
                if breakDelimiters.contains(ch), next < token.endIndex, !breakDelimiters.contains(token[next]) {
                    result.append("\u{200B}")
                }
                idx = next
            }
        }
        var index = text.startIndex
        while index < text.endIndex {
            if text[index].isWhitespace {
                flushToken(upTo: index)
                result.append(text[index])
                index = text.index(after: index)
                tokenStart = index
            } else {
                index = text.index(after: index)
            }
        }
        flushToken(upTo: text.endIndex)
        return result
    }

    /// Word-boundary excerpt for VoiceOver labels: collapses line breaks into spaces and, when the text exceeds
    /// `maxCharacters`, cuts at the last word boundary and appends `", more"` within `maxCharacters` (UX 23).
    public static func spokenExcerpt(_ text: String, maxCharacters: Int = 120) -> String {
        guard maxCharacters > 0 else { return "" }
        var flattened = ""
        flattened.reserveCapacity(min(text.count, maxCharacters + 16))
        var pendingSpace = false
        for ch in text {
            if ch == "\u{200B}" { continue }
            if ch.isNewline {
                if !flattened.isEmpty { pendingSpace = true }
            } else if ch.isWhitespace {
                if !flattened.isEmpty { pendingSpace = true }
            } else {
                if pendingSpace {
                    flattened.append(" ")
                    pendingSpace = false
                }
                flattened.append(ch)
            }
        }
        guard flattened.count > maxCharacters else { return flattened }
        let suffix = String(localized: ", more")
        guard maxCharacters > suffix.count else { return String(flattened.prefix(maxCharacters)) }
        let limit = maxCharacters - suffix.count
        let prefix = String(flattened.prefix(limit))
        let nextIndex = flattened.index(flattened.startIndex, offsetBy: limit)
        let cut: String = if flattened[nextIndex].isWhitespace {
            prefix.trimmingCharacters(in: .whitespaces)
        } else if let space = prefix.lastIndex(where: \.isWhitespace),
                  prefix.distance(from: prefix.startIndex, to: space) >= limit / 2
        {
            String(prefix[..<space]).trimmingCharacters(in: .whitespaces)
        } else {
            prefix.trimmingCharacters(in: .whitespaces)
        }
        return cut + suffix
    }

    /// Strips Hebrew niqqud (`\u{0591}`–`\u{05C7}`) and folds Hebrew final letters (`ךםןףץ` → `כמנפצ`) for search
    /// matching (UX 21). Fast-paths strings without Hebrew UTF-8 lead bytes (`0xD6`, `0xD7`) without allocating.
    public static func normalizeHebrewForSearch(_ value: String) -> String {
        guard value.utf8.contains(where: { $0 == 0xD6 || $0 == 0xD7 }) else { return value }
        var scalars = String.UnicodeScalarView()
        scalars.reserveCapacity(value.unicodeScalars.count)
        for scalar in value.unicodeScalars {
            // Preserve Hebrew punctuation (maqaf U+05BE, paseq U+05C0, sof pasuq U+05C3) as word separators while
            // stripping cantillation and niqqud vowel marks.
            if scalar.value == 0x05BE || scalar.value == 0x05C0 || scalar.value == 0x05C3 {
                scalars.append(" ")
                continue
            }
            if (0x0591...0x05C7).contains(scalar.value) { continue }
            switch scalar.value {
            case 0x05DA: scalars.append("כ") // ך → כ
            case 0x05DD: scalars.append("מ") // ם → מ
            case 0x05DF: scalars.append("נ") // ן → נ
            case 0x05E3: scalars.append("פ") // ף → פ
            case 0x05E5: scalars.append("צ") // ץ → צ
            default: scalars.append(scalar)
            }
        }
        return String(scalars)
    }
}
