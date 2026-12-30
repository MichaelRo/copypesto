// SPDX-License-Identifier: MIT
import Foundation

/// Editorial short-text specimens (C2): single-line display headlines (`24 pt` / `18 pt`), monospaced technical
/// tokens (`v2.4.1`, `PR-1842`, `ERR_TIMED_OUT`), and 2-line micro-notes (`Headline` + muted `Subhead`).
/// Gate 0: NEVER magnifies standalone 4–8 digit numeric codes / OTPs (including Unicode digits, non-breaking spaces,
/// typographic dashes, `G-482910` 2FA codes, or 2-line notes containing an OTP line).
public enum ShortTextSpecimen: Equatable, Sendable {
    case headline(text: String, points: Double, tracking: Double, isMonospaced: Bool)
    case twoLineNote(headline: String, subhead: String)
    case ipAddress(address: String, suffix: String?)
    case uuid(prefix: String, rest: String)
    case appLink(appName: String, scheme: String, target: String?, symbolName: String)
    case hostname(subdomain: String?, domain: String)
    case filePath(basename: String, parent: String, isDirectory: Bool)
    case isoTimestamp(timestamp: TimeInterval, original: String)
    case cron(expression: String, summary: String)
    case checksum(algorithm: String, prefix: String, suffix: String)

    public static let shortTextLimit = 48
    public static let technicalMaxLimit = 256
    public static let headlineLimit = 24
    public static let twoLineTotalLimit = 44
    public static let twoLineHeadlineLimit = 26
    public static let twoLineSubheadLimit = 32

    public static func parse(_ raw: String) -> ShortTextSpecimen? {
        let display = CardPreviewText.display(raw)
        guard !display.isEmpty, display.count <= technicalMaxLimit else { return nil }
        guard GlyphSpecimen.parse(display) == nil, !isLikelyOTPCode(display) else { return nil }

        if !display.contains("\n"), let technical = parseSingleLineTechnical(display) {
            return technical
        }

        guard display.count <= shortTextLimit else { return nil }
        if display.contains("\n") { return parseTwoLineNote(display) }
        if isGitSHA(display) {
            return .headline(text: display, points: display.count <= 12 ? 18 : 13.5, tracking: 0, isMonospaced: true)
        }
        if isTechnicalToken(display) {
            return .headline(text: display, points: display.count <= 16 ? 20 : 17, tracking: 0, isMonospaced: true)
        }
        if looksLikeDenseCodeExpression(display) { return nil }

        let isPrimary = display.count <= headlineLimit
        return .headline(
            text: display, points: isPrimary ? 24 : 18, tracking: isPrimary ? -0.4 : -0.2, isMonospaced: false
        )
    }

    private static func parseSingleLineTechnical(_ display: String) -> ShortTextSpecimen? {
        parseIPv4(display)
            ?? parseIPv6(display)
            ?? parseUUID(display)
            ?? parseChecksum(display)
            ?? parseISOTimestamp(display)
            ?? parseAppLink(display)
            ?? parseCron(display)
            ?? parseFilePath(display)
            ?? parseHostname(display)
    }

    private static func looksLikeDenseCodeExpression(_ text: String) -> Bool {
        if text.contains("{\"") || text.contains("\":") { return true }
        if text.contains("{{") || text.contains("}}") {
            return !SnippetSyntax.containsValidPlaceholder(in: text)
        }
        let codePunctCount = text.count(where: { "{}[]();=<>".contains($0) })
        return codePunctCount >= 4
    }

    private static func parseTwoLineNote(_ display: String) -> ShortTextSpecimen? {
        let lines = display.split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard lines.count == 2 else { return nil }
        let first = lines[0]
        let second = lines[1]
        guard first.count <= twoLineHeadlineLimit,
              second.count <= twoLineSubheadLimit,
              first.count + second.count <= twoLineTotalLimit else { return nil }
        // Gate 0: never magnify a 2-line note where either line is an OTP code (e.g. "482910\nGoogle").
        if isLikelyOTPCode(first) || isLikelyOTPCode(second) { return nil }
        // Don't hijack Markdown headings, checklists, bullets, or quotes — those belong to StructuredTextPreview.
        if first.hasPrefix("#") || first.hasPrefix("- ") || first.hasPrefix("* ") || first.hasPrefix("> ")
            || second.hasPrefix("- ") || second.hasPrefix("* ") || second.hasPrefix("> ")
        {
            return nil
        }
        return .twoLineNote(headline: first, subhead: second)
    }

    /// True for bare numeric verification codes like `482910`, `482 910`, `482\u{00A0}910`, `482–910`, Unicode decimal
    /// digits (`٤٨٢٩١٠`), or single-letter-prefixed 2FA codes like `G-482910` (4–8 digits).
    public static func isLikelyOTPCode(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }

        // Check optional single ASCII letter + dash/space prefix (e.g. Google's "G-482910" or "G 482 910").
        var scan = trimmed[...]
        if scan.count >= 6, let first = scan.first, first.isASCII, first.isLetter {
            let afterFirst = scan.index(after: scan.startIndex)
            if afterFirst < scan.endIndex, isDash(scan[afterFirst]) || scan[afterFirst].isWhitespace {
                scan = scan[scan.index(after: afterFirst)...]
            }
        }

        var digits = 0
        for scalar in scan.unicodeScalars {
            if scalar.properties.generalCategory == .decimalNumber {
                digits += 1
            } else if scalar.properties.isWhitespace || isDashScalar(scalar) {
                continue
            } else {
                return false
            }
        }
        return (4...8).contains(digits)
    }

    private static func isDash(_ ch: Character) -> Bool {
        ch.unicodeScalars.count == 1 && ch.unicodeScalars.first.map(isDashScalar) == true
    }

    private static func isDashScalar(_ scalar: Unicode.Scalar) -> Bool {
        scalar == "-" || (0x2010...0x2015).contains(scalar.value) || scalar.value == 0x2212
    }

    /// Single-token IPv4 address with optional `/0..32` CIDR prefix or `:port` suffix.
    private static func parseIPv4(_ text: String) -> ShortTextSpecimen? {
        guard !text.contains(where: \.isWhitespace) else { return nil }
        var address = text
        var suffix: String?
        if let slash = text.firstIndex(of: "/") {
            let prefixLen = String(text[text.index(after: slash)...])
            guard (1...2).contains(prefixLen.count), let bits = Int(prefixLen), (0...32).contains(bits) else {
                return nil
            }
            address = String(text[..<slash])
            suffix = "/\(bits)"
        } else if let colon = text.firstIndex(of: ":") {
            let portStr = String(text[text.index(after: colon)...])
            guard (1...5).contains(portStr.count), let port = Int(portStr), (1...65_535).contains(port) else {
                return nil
            }
            address = String(text[..<colon])
            suffix = ":\(port)"
        }
        let octets = address.split(separator: ".", omittingEmptySubsequences: false)
        guard octets.count == 4,
              octets.allSatisfy({ part in
                  (1...3).contains(part.count)
                      && part.allSatisfy { $0.isASCII && $0.isNumber }
                      && Int(part).map { (0...255).contains($0) } == true
              }) else { return nil }
        return .ipAddress(address: address, suffix: suffix)
    }

    /// Standard 36-character `8-4-4-4-12` hex UUID.
    private static func parseUUID(_ text: String) -> ShortTextSpecimen? {
        guard text.count == 36 else { return nil }
        let parts = text.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 5,
              parts[0].count == 8, parts[1].count == 4, parts[2].count == 4,
              parts[3].count == 4, parts[4].count == 12,
              parts.allSatisfy({ $0.allSatisfy(\.isHexDigit) }) else { return nil }
        let prefix = String(parts[0])
        return .uuid(prefix: prefix, rest: String(text.dropFirst(8)))
    }

    /// Lowercase hex Git commit SHA (7–12 short or 40 full chars) containing both letters `a–f` and digits `0–9`.
    private static func isGitSHA(_ text: String) -> Bool {
        guard (7...12).contains(text.count) || text.count == 40 else { return false }
        var hasHexLetter = false
        var hasDigit = false
        for scalar in text.unicodeScalars {
            if (0x30...0x39).contains(scalar.value) {
                hasDigit = true
            } else if (0x61...0x66).contains(scalar.value) {
                hasHexLetter = true
            } else {
                return false
            }
        }
        return hasHexLetter && hasDigit
    }

    /// Single-token technical identifiers like `v2.4.1`, `PR-1842`, `ERR_TIMED_OUT`, `0x4F2A`.
    private static func isTechnicalToken(_ text: String) -> Bool {
        guard text.count >= 3, text.count <= 24, !text.contains(where: \.isWhitespace) else { return false }
        var hasLetter = false
        var hasDigit = false
        var hasTechPunct = false
        for ch in text {
            guard ch.isASCII else { return false }
            if ch.isLetter {
                hasLetter = true
            } else if ch.isNumber {
                hasDigit = true
            } else if ch == "-" || ch == "_" || ch == "." || ch == ":" || ch == "/" {
                hasTechPunct = true
            } else {
                return false
            }
        }
        if text.hasPrefix("0x") || text.hasPrefix("0X"), hasDigit { return true }
        if hasLetter, hasDigit, hasTechPunct { return true }
        if text.contains("_"), hasLetter, text == text.uppercased() { return true }
        return false
    }
}
