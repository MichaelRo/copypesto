// SPDX-License-Identifier: MIT
import Foundation

/// Display-only text hardening shared across cards, file summaries, and hover/detail popovers.
/// Never mutates stored clipboard payloads, search indexes, or what Pesto writes back on paste.
public enum DisplayTextSanitizer {
    /// Strips Unicode bidirectional override, embedding, isolate, and directional-mark spoofing scalars
    /// (`U+202A–202E`, `U+2066–2069`, `U+061C`, `U+200E`, `U+200F`) while preserving genuine RTL text (Hebrew/Arabic).
    public static func stripBidiOverrides(_ text: String) -> String {
        guard !text.isEmpty else { return text }
        // All stripped bidi control scalars start with UTF-8 lead byte 0xE2 (U+200E/200F/202A-202E/2066-2069)
        // or 0xD8 (U+061C); fast-path pure ASCII and most Latin text without scalar decoding.
        let hasCandidateLeadByte = text.utf8.contains { $0 == 0xE2 || $0 == 0xD8 }
        guard hasCandidateLeadByte else { return text }
        var needsStrip = false
        for scalar in text.unicodeScalars where isBidiControl(scalar) {
            needsStrip = true
            break
        }
        guard needsStrip else { return text }
        var out = String.UnicodeScalarView()
        out.reserveCapacity(text.unicodeScalars.count)
        for scalar in text.unicodeScalars where !isBidiControl(scalar) {
            out.append(scalar)
        }
        return String(out)
    }

    /// True for Unicode directional override/embedding/isolate/mark scalars used in Trojan Source and filename spoofs.
    @inline(__always)
    public static func isBidiControl(_ scalar: Unicode.Scalar) -> Bool {
        let value = scalar.value
        return (0x202A...0x202E).contains(value)
            || (0x2066...0x2069).contains(value)
            || value == 0x200E
            || value == 0x200F
            || value == 0x061C
    }

    /// Prevents horizontal whitespace padding attacks (e.g. 400 spaces hiding a trailing `; rm` command off-card)
    /// while preserving normal code indentation up to `maxLeadingSpaces` and short spacing runs up to `maxInlineRun`.
    public static func compactHorizontalWhitespace(
        _ line: String,
        maxLeadingSpaces: Int = 8,
        maxInlineRun: Int = 4
    )
    -> String {
        guard !line.isEmpty else { return line }
        var result = ""
        result.reserveCapacity(min(line.count, 128))
        var atLineStart = true
        var leadingWidth = 0
        var inlineSpaceCount = 0
        var inlineBuffer = ""

        func flushInlineSpaces() {
            guard inlineSpaceCount > 0 else { return }
            if inlineSpaceCount > maxInlineRun {
                result.append(" ")
            } else {
                result.append(inlineBuffer)
            }
            inlineSpaceCount = 0
            inlineBuffer.removeAll(keepingCapacity: true)
        }

        for ch in line {
            let isHorizontalSpace = ch.isWhitespace && !ch.isNewline
            if atLineStart {
                if isHorizontalSpace {
                    let width = ch == "\t" ? 2 : 1
                    if leadingWidth < maxLeadingSpaces {
                        let allowed = min(width, maxLeadingSpaces - leadingWidth)
                        if ch == "\t", allowed == 2 {
                            result.append("\t")
                        } else {
                            result.append(contentsOf: repeatElement(" ", count: allowed))
                        }
                        leadingWidth += allowed
                    }
                    continue
                }
                atLineStart = false
            }
            if isHorizontalSpace {
                inlineSpaceCount += 1
                if inlineSpaceCount <= maxInlineRun {
                    inlineBuffer.append(ch == "\t" ? " " : ch)
                }
            } else {
                flushInlineSpaces()
                result.append(ch)
            }
        }
        flushInlineSpaces()
        return result
    }
}
