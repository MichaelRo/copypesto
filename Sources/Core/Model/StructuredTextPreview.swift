// SPDX-License-Identifier: MIT
import Foundation

/// Quiet editorial structure for Markdown, checklists, hanging bullets, blockquotes, and inline `**bold**` / `` `code`
/// ``
/// runs (C3). Strictly linear O(n) single pass over bounded `≤ 500` character previews; display only.
public struct StructuredTextPreview: Equatable, Sendable {
    public enum InlineSpan: Equatable, Sendable {
        case plain(String)
        case bold(String)
        case code(String)
    }

    public enum Block: Equatable, Sendable {
        case heading(level: Int, spans: [InlineSpan])
        case checklist(checked: Bool, spans: [InlineSpan])
        case bullet(marker: String, spans: [InlineSpan])
        case quote(spans: [InlineSpan])
        case paragraph(spans: [InlineSpan])
    }

    public let blocks: [Block]
    public let hasStructure: Bool

    public static let maxBlocks = 10

    public init(blocks: [Block], hasStructure: Bool) {
        self.blocks = blocks
        self.hasStructure = hasStructure
    }

    /// Returns a structured preview only when the text contains recognizable Markdown/list/quote/inline cues.
    /// Plain prose returns `nil` so cards take the standard fast path. Bare carriage returns (`\r` not followed by
    /// `\n`) reject structural parsing so CR overwrite payloads cannot spoof Markdown headings.
    public static func parse(_ raw: String) -> StructuredTextPreview? {
        guard !containsBareCarriageReturn(raw) else { return nil }
        let display = CardPreviewText.display(raw)
        guard !display.isEmpty else { return nil }
        let bounded = display.count > CardPreviewText.previewLength
            ? String(display.prefix(CardPreviewText.previewLength)) : display

        let lines = bounded.components(separatedBy: "\n")
        var blocks: [Block] = []
        blocks.reserveCapacity(min(lines.count, maxBlocks))
        var hasStructure = false
        var previousWasBlankOrStructured = true

        for line in lines {
            guard blocks.count < maxBlocks else { break }
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty {
                previousWasBlankOrStructured = true
                continue
            }

            if previousWasBlankOrStructured, let heading = parseHeading(trimmed) {
                blocks.append(heading)
                hasStructure = true
                previousWasBlankOrStructured = true
            } else if let checklist = parseChecklist(trimmed) {
                blocks.append(checklist)
                hasStructure = true
                previousWasBlankOrStructured = true
            } else if let bullet = parseBullet(trimmed) {
                blocks.append(bullet)
                hasStructure = true
                previousWasBlankOrStructured = true
            } else if let quote = parseQuote(trimmed) {
                blocks.append(quote)
                hasStructure = true
                previousWasBlankOrStructured = true
            } else {
                let (spans, styled) = parseInlineSpans(trimmed)
                if styled { hasStructure = true }
                blocks.append(.paragraph(spans: spans))
                previousWasBlankOrStructured = false
            }
        }

        guard hasStructure, !blocks.isEmpty else { return nil }
        return StructuredTextPreview(blocks: blocks, hasStructure: true)
    }

    private static func containsBareCarriageReturn(_ text: String) -> Bool {
        let bytes = Array(text.utf8)
        for index in bytes.indices where bytes[index] == 0x0D {
            let next = index + 1
            if next >= bytes.count || bytes[next] != 0x0A {
                return true
            }
        }
        return false
    }

    private static func parseHeading(_ line: String) -> Block? {
        var hashes = 0
        var idx = line.startIndex
        while idx < line.endIndex, line[idx] == "#", hashes < 6 {
            hashes += 1
            idx = line.index(after: idx)
        }
        guard hashes >= 1, idx < line.endIndex, line[idx] == " " else { return nil }
        let rest = String(line[line.index(after: idx)...]).trimmingCharacters(in: .whitespaces)
        guard !rest.isEmpty else { return nil }
        let (spans, _) = parseInlineSpans(rest)
        return .heading(level: hashes, spans: spans)
    }

    private static func parseChecklist(_ line: String) -> Block? {
        let prefixes: [(String, Bool)] = [
            ("- [ ] ", false), ("* [ ] ", false),
            ("- [x] ", true), ("- [X] ", true), ("* [x] ", true), ("* [X] ", true)
        ]
        for (prefix, checked) in prefixes where line.hasPrefix(prefix) {
            let rest = String(line.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
            guard !rest.isEmpty else { return nil }
            let (spans, _) = parseInlineSpans(rest)
            return .checklist(checked: checked, spans: spans)
        }
        return nil
    }

    private static func parseBullet(_ line: String) -> Block? {
        if line.hasPrefix("- ") || line.hasPrefix("* ") || line.hasPrefix("\u{2022} ") {
            let rest = String(line.dropFirst(2)).trimmingCharacters(in: .whitespaces)
            guard !rest.isEmpty else { return nil }
            let (spans, _) = parseInlineSpans(rest)
            return .bullet(marker: "\u{2022}", spans: spans)
        }
        // Ordered list: `1. Item`, `2) Item` (1–2 digits).
        var digits = ""
        var idx = line.startIndex
        while idx < line.endIndex, line[idx].isASCII, line[idx].isNumber, digits.count < 2 {
            digits.append(line[idx])
            idx = line.index(after: idx)
        }
        guard !digits.isEmpty, idx < line.endIndex, line[idx] == "." || line[idx] == ")" else { return nil }
        let afterPunct = line.index(after: idx)
        guard afterPunct < line.endIndex, line[afterPunct] == " " else { return nil }
        let rest = String(line[line.index(after: afterPunct)...]).trimmingCharacters(in: .whitespaces)
        guard !rest.isEmpty else { return nil }
        let (spans, _) = parseInlineSpans(rest)
        return .bullet(marker: "\(digits).", spans: spans)
    }

    private static func parseQuote(_ line: String) -> Block? {
        guard line.hasPrefix("> ") else { return nil }
        let rest = String(line.dropFirst(2)).trimmingCharacters(in: .whitespaces)
        guard !rest.isEmpty else { return nil }
        let (spans, _) = parseInlineSpans(rest)
        return .quote(spans: spans)
    }

    /// Single-pass O(n) inline parser for `**bold**` and `` `code` `` spans. Unclosed delimiters degrade to plain text.
    static func parseInlineSpans(_ text: String) -> (spans: [InlineSpan], hasStyledSpan: Bool) {
        guard text.contains("*") || text.contains("`") else {
            return ([.plain(text)], false)
        }
        var spans: [InlineSpan] = []
        var buffer = ""
        var hasStyled = false
        var noMoreBackticks = false
        var noMoreBold = false
        var idx = text.startIndex

        func flushPlain() {
            if !buffer.isEmpty {
                spans.append(.plain(buffer))
                buffer = ""
            }
        }

        while idx < text.endIndex {
            let ch = text[idx]
            if ch == "`", !noMoreBackticks {
                let start = text.index(after: idx)
                if let close = text[start...].firstIndex(of: "`"), close > start {
                    flushPlain()
                    spans.append(.code(String(text[start..<close])))
                    hasStyled = true
                    idx = text.index(after: close)
                    continue
                }
                noMoreBackticks = true
            } else if ch == "*", !noMoreBold {
                let next = text.index(after: idx)
                if next < text.endIndex, text[next] == "*" {
                    let start = text.index(after: next)
                    if let closeRange = text.range(of: "**", range: start..<text.endIndex),
                       closeRange.lowerBound > start
                    {
                        flushPlain()
                        spans.append(.bold(String(text[start..<closeRange.lowerBound])))
                        hasStyled = true
                        idx = closeRange.upperBound
                        continue
                    }
                    noMoreBold = true
                }
            }
            buffer.append(ch)
            idx = text.index(after: idx)
        }
        flushPlain()
        return (spans.isEmpty ? [.plain(text)] : spans, hasStyled)
    }
}
