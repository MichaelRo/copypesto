// SPDX-License-Identifier: MIT
import Foundation

extension SensitiveContentDetector {
    /// Zero-allocation single-pass Substring check replacing multi-pass `.split`/`.components`/regex scans (P1-6).
    static func isStructuredDocumentOrMarkdown(_ text: String) -> Bool {
        var nonEmptyLines = 0
        var totalWords = 0
        var hasHeading = false
        var proseParagraphs = 0

        var currentParaWords = 0
        var currentParaHasPunctuation = false

        func flushParagraph() {
            if currentParaWords >= 6, currentParaHasPunctuation {
                proseParagraphs += 1
            }
            currentParaWords = 0
            currentParaHasPunctuation = false
        }

        var idx = text.startIndex
        while idx < text.endIndex {
            let lineStart = idx
            while idx < text.endIndex, !text[idx].isNewline {
                idx = text.index(after: idx)
            }
            let line = text[lineStart..<idx]
            let isLF = idx < text.endIndex && text[idx] == "\n"
            if idx < text.endIndex {
                idx = text.index(after: idx)
            }

            if line.isEmpty {
                if isLF { flushParagraph() }
                continue
            }
            let trimmedLine = trimHorizontalSpaces(line)
            if trimmedLine.isEmpty {
                continue
            }
            nonEmptyLines += 1
            if !hasHeading, startsWithMarkdownHeading(line) {
                hasHeading = true
            }
            let words = countWords(in: trimmedLine)
            totalWords += words
            currentParaWords += words
            if !currentParaHasPunctuation, trimmedLine.contains(".") || trimmedLine.contains(",") {
                currentParaHasPunctuation = true
            }
            if nonEmptyLines >= 3, totalWords >= 20, hasHeading || proseParagraphs >= 2 {
                return true
            }
        }
        flushParagraph()
        return nonEmptyLines >= 3 && totalWords >= 20 && (hasHeading || proseParagraphs >= 2)
    }

    private static func trimHorizontalSpaces(_ slice: Substring) -> Substring {
        var start = slice.startIndex
        var end = slice.endIndex
        while start < end, slice[start].isWhitespace, !slice[start].isNewline {
            start = slice.index(after: start)
        }
        while end > start {
            let prev = slice.index(before: end)
            if slice[prev].isWhitespace, !slice[prev].isNewline {
                end = prev
            } else {
                break
            }
        }
        return slice[start..<end]
    }

    private static func startsWithMarkdownHeading(_ line: Substring) -> Bool {
        var idx = line.startIndex
        var hashes = 0
        while idx < line.endIndex, line[idx] == "#", hashes < 7 {
            hashes += 1
            idx = line.index(after: idx)
        }
        guard (1...6).contains(hashes), idx < line.endIndex, line[idx].isWhitespace else { return false }
        while idx < line.endIndex, line[idx].isWhitespace {
            idx = line.index(after: idx)
        }
        return idx < line.endIndex
    }

    private static func countWords(in line: Substring) -> Int {
        var count = 0
        var inWord = false
        for char in line {
            if char.isWhitespace {
                inWord = false
            } else if !inWord {
                inWord = true
                count += 1
            }
        }
        return count
    }

    /// The card wears the category as a badge, so the mask is dots and, where there is one, a count: a label in the
    /// text said the same thing twice.
    public static let dotsOnlyMask = "••••"

    static func hiddenCountMask(_ count: Int) -> String {
        "•••• (" + String(localized: "\(count) characters hidden") + ")"
    }

    /// Formats a mask for a sensitive clip category at render time, for a clip that stored none.
    public static func localizedMask(for category: SensitivityCategory, count: Int? = nil) -> String {
        switch category {
        case .creditCard: "•••• •••• •••• ••••"
        case .ssn: "•••-••-••••"
        case .jwt, .apiKey:
            if let count, count > 0 { hiddenCountMask(count) } else { dotsOnlyMask }
        case .oauthToken, .privateKey, .password: dotsOnlyMask
        case .credential: String(localized: "Hidden credential")
        case .markedSecret: dotsOnlyMask
        }
    }

    private static let oldCountMasks: [NSRegularExpression] = [
        #"^API key •••• \((\d+) characters? hidden\)$"#,
        #"^JWT \((\d+) characters?, 3 parts\)$"#,
        #"^Password hash \((\d+) characters?\)$"#
    ].compactMap { try? NSRegularExpression(pattern: $0) }

    /// A mask stored by an older version, in the form the card shows now. A mask already in the new form, or one that
    /// carries information the badge does not (a vendor, the last four digits, the app that hid it), comes back as it
    /// was, so the rewrite is idempotent.
    public static func modernisedMask(_ mask: String) -> String {
        switch mask {
        case "Password line (hidden)", "Secret assignment (hidden)", "Access token (hidden)",
             "•••• (private key hidden)":
            return dotsOnlyMask
        case "•••-••-•••• (SSN)": return "•••-••-••••"
        case _ where mask.hasPrefix("🔒 ") && mask.hasSuffix("PRIVATE KEY"): return dotsOnlyMask
        default: break
        }
        if mask.hasSuffix(" (card number in text)") {
            return String(mask.dropLast(" (card number in text)".count))
        }
        let range = NSRange(mask.startIndex..., in: mask)
        for regex in oldCountMasks {
            if let match = regex.firstMatch(in: mask, range: range),
               let digits = Range(match.range(at: 1), in: mask), let count = Int(mask[digits])
            {
                return hiddenCountMask(count)
            }
        }
        return mask
    }
}
