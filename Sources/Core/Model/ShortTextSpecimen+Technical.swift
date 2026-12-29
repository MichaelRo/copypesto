// SPDX-License-Identifier: MIT
import Darwin
import Foundation

extension ShortTextSpecimen {
    // MARK: - IPv6 (`2001:db8:85a3::8a2e:370:7334`, `fe80::1/64`)

    static func parseIPv6(_ text: String) -> ShortTextSpecimen? {
        guard !text.contains(where: \.isWhitespace), text.count <= 64 else { return nil }
        var address = text
        var suffix: String?
        if let slash = text.firstIndex(of: "/") {
            let prefixStr = String(text[text.index(after: slash)...])
            guard (1...3).contains(prefixStr.count),
                  prefixStr.allSatisfy({ $0.isASCII && $0.isNumber }),
                  let bits = Int(prefixStr), (0...128).contains(bits) else { return nil }
            address = String(text[..<slash])
            suffix = "/\(bits)"
        }
        if address.hasPrefix("["), address.hasSuffix("]") {
            address = String(address.dropFirst().dropLast())
        }
        let colonCount = address.count(where: { $0 == ":" })
        guard colonCount >= 2, !address.isEmpty else { return nil }
        var addr = in6_addr()
        guard address.withCString({ inet_pton(AF_INET6, $0, &addr) }) == 1 else { return nil }
        return .ipAddress(address: address.lowercased(), suffix: suffix)
    }

    // MARK: - Allowlisted App Deep Links (`obsidian://`, `slack://`, `vscode://`, ...)

    private struct AppSchemeInfo {
        let appName: String
        let symbolName: String
    }

    private static let allowedAppSchemes: [String: AppSchemeInfo] = [
        "obsidian": AppSchemeInfo(appName: "Obsidian", symbolName: "doc.text"),
        "slack": AppSchemeInfo(appName: "Slack", symbolName: "bubble.left.and.bubble.right"),
        "raycast": AppSchemeInfo(appName: "Raycast", symbolName: "command"),
        "vscode": AppSchemeInfo(appName: "VS Code", symbolName: "chevron.left.forwardslash.chevron.right"),
        "cursor": AppSchemeInfo(appName: "Cursor", symbolName: "chevron.left.forwardslash.chevron.right"),
        "notion": AppSchemeInfo(appName: "Notion", symbolName: "doc.plaintext"),
        "linear": AppSchemeInfo(appName: "Linear", symbolName: "checklist"),
        "figma": AppSchemeInfo(appName: "Figma", symbolName: "square.on.circle"),
        "pesto": AppSchemeInfo(appName: "Pesto", symbolName: "doc.on.clipboard"),
        "bear": AppSchemeInfo(appName: "Bear", symbolName: "note.text"),
        "things": AppSchemeInfo(appName: "Things", symbolName: "checkmark.circle"),
        "mailto": AppSchemeInfo(appName: "Mail", symbolName: "envelope")
    ]

    static func parseAppLink(_ text: String) -> ShortTextSpecimen? {
        guard !text.contains(where: \.isWhitespace), let colonIdx = text.firstIndex(of: ":") else { return nil }
        let scheme = String(text[..<colonIdx]).lowercased()
        guard let info = allowedAppSchemes[scheme] else { return nil }
        if scheme == "mailto" {
            let remainder = String(text[text.index(after: colonIdx)...])
            let beforeQuery = remainder.firstIndex(of: "?").map { String(remainder[..<$0]) } ?? remainder
            let cleaned = DisplayTextSanitizer.stripBidiOverrides(beforeQuery)
            guard cleaned.contains("@"), cleaned.contains(".") else { return nil }
            return .appLink(appName: info.appName, scheme: scheme, target: cleaned, symbolName: info.symbolName)
        }
        guard text.lowercased().hasPrefix("\(scheme)://"),
              let components = URLComponents(string: text) else { return nil }

        let target: String?
        if scheme == "obsidian" {
            let items = components.queryItems ?? []
            let vault = items.first { $0.name == "vault" }?.value
            let fileRaw = items.first { $0.name == "file" || $0.name == "path" }?.value
            let fileBase = fileRaw.map { ($0 as NSString).lastPathComponent }
            let parts = [vault, fileBase].compactMap { raw -> String? in
                guard let raw else { return nil }
                let clean = DisplayTextSanitizer.stripBidiOverrides(raw).trimmingCharacters(in: .whitespacesAndNewlines)
                return clean.isEmpty ? nil : clean
            }
            target = parts.isEmpty ? components.host : parts.joined(separator: " \u{203A} ")
        } else {
            // Strip query strings by default so tokens/secrets in app links never display on the card.
            let host = components.host.map { DisplayTextSanitizer.stripBidiOverrides($0) } ?? ""
            let path = DisplayTextSanitizer.stripBidiOverrides(components.path)
            let combined = (host + (path == "/" ? "" : path)).trimmingCharacters(in: .whitespaces)
            target = combined.isEmpty ? nil : combined
        }
        return .appLink(appName: info.appName, scheme: scheme, target: target, symbolName: info.symbolName)
    }

    // MARK: - Bare Hostname / FQDN (stays `.text`, NEVER `.url` — zero network fetches!)

    private static let hostnameTLDs: Set<String> = [
        "com", "net", "org", "io", "dev", "app", "ai", "co", "cloud", "tech", "xyz", "me", "info", "biz",
        "edu", "gov", "mil", "int", "internal", "local", "corp", "lan", "arpa",
        "uk", "de", "fr", "il", "jp", "ca", "au", "nl", "se", "ch", "eu", "es", "it", "br", "in", "kr",
        "cn", "sg", "nz", "ie", "be", "at", "dk", "fi", "no", "pl", "cz", "pt", "mx", "ar", "za"
    ]

    static func parseHostname(_ text: String) -> ShortTextSpecimen? {
        guard !text.contains(where: \.isWhitespace),
              text.count >= 4, text.count <= 128,
              !text.contains("/"), !text.contains(":"), !text.contains("@"),
              text == text.lowercased() else { return nil }
        let labels = text.split(separator: ".", omittingEmptySubsequences: false)
        // Require ≥ 3 labels (subdomain.domain.tld) OR a 2-label host with a hyphen/digit or common web TLD,
        // and never match filenames (`README.md`, `app.py`, `install.sh`, `main.rs`, `foo.tar.gz`).
        guard labels.count >= 2, let tld = labels.last, hostnameTLDs.contains(String(tld)) else { return nil }
        let validLabels = labels.allSatisfy { label in
            guard (1...63).contains(label.count),
                  let first = label.first, let last = label.last,
                  first.isASCII, first.isLetter || first.isNumber,
                  last.isASCII, last.isLetter || last.isNumber else { return false }
            return label.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }
        }
        guard validLabels else { return nil }
        // For 2-label domains like `example.com`, require a classic web TLD and non-file second label;
        // 3+ labels (like `usea1-hyper-automate-int.sentinelone.net`) are strong FQDN signals.
        if labels.count == 2 {
            let commonTwoLabelTLDs: Set = ["com", "net", "org", "io", "dev", "app", "ai", "edu", "gov"]
            guard commonTwoLabelTLDs.contains(String(tld)), labels[0].count >= 3 else { return nil }
        }
        let domain = labels.suffix(2).joined(separator: ".")
        let subdomain = labels.count > 2 ? labels.dropLast(2).joined(separator: ".") : nil
        return .hostname(subdomain: subdomain, domain: domain)
    }

    // MARK: - POSIX & Home-Relative File Paths (pure string parse — zero filesystem I/O)

    static func parseFilePath(_ text: String) -> ShortTextSpecimen? {
        guard text.count >= 4, text.count <= 240, !text.contains("://") else { return nil }
        let hasValidPrefix = text.hasPrefix("/") && !text.hasPrefix("//")
            || text.hasPrefix("~/")
            || text.hasPrefix("./")
            || text.hasPrefix("../")
        guard hasValidPrefix else { return nil }
        // Reject prose containing multiple spaces or sentence endings.
        if text.contains("  ") || text.hasSuffix("?") || text.hasSuffix("!") { return nil }
        let isDirectory = text.hasSuffix("/")
        let trimmedSlash = isDirectory ? String(text.dropLast()) : text
        let parts = trimmedSlash.split(separator: "/", omittingEmptySubsequences: true)
        guard parts.count >= 2, let last = parts.last else { return nil }
        let basename = DisplayTextSanitizer.stripBidiOverrides(String(last))
        guard !basename.isEmpty, basename.count <= 120 else { return nil }
        let prefix = text.hasPrefix("~/") ? "~/" : (text.hasPrefix("./") ? "./" : (text.hasPrefix("../") ? "../" : "/"))
        let parentParts = parts.dropLast()
        let parent: String
        if prefix == "/" {
            parent = "/" + parentParts.joined(separator: "/")
        } else if prefix == "~/" || prefix == "./" {
            let tail = parentParts.dropFirst()
            parent = tail.isEmpty ? String(prefix.dropLast()) : prefix + tail.joined(separator: "/")
        } else {
            parent = parentParts.joined(separator: "/")
        }
        return .filePath(basename: basename, parent: parent, isDirectory: isDirectory || !basename.contains("."))
    }

    // MARK: - ISO-8601 / RFC 3339 Timestamps

    private static let iso8601Regex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"^\d{4}-\d{2}-\d{2}[T ]\d{2}:\d{2}:\d{2}(?:\.\d{1,9})?(?:Z|[+-]\d{2}:?\d{2})$"#
    )

    static func parseISOTimestamp(_ text: String) -> ShortTextSpecimen? {
        guard (20...38).contains(text.count),
              let regex = iso8601Regex,
              regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil else { return nil }
        let normalized = text.replacingOccurrences(of: " ", with: "T")
        let withFractional = ISO8601DateFormatter()
        withFractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = withFractional.date(from: normalized) {
            return .isoTimestamp(timestamp: date.timeIntervalSince1970, original: text)
        }
        let standard = ISO8601DateFormatter()
        standard.formatOptions = [.withInternetDateTime]
        guard let date = standard.date(from: normalized) else { return nil }
        return .isoTimestamp(timestamp: date.timeIntervalSince1970, original: text)
    }

    // MARK: - 5-Field Cron Expressions (`*/5 * * * *`, `0 9 * * 1-5`)

    static func parseCron(_ text: String) -> ShortTextSpecimen? {
        guard text.count >= 9, text.count <= 48 else { return nil }
        let fields = text.split(whereSeparator: \.isWhitespace).map(String.init)
        guard fields.count == 5 else { return nil }
        // Require at least one cron operator (`*`, `/`, `-`, `,`) so plain 5 numbers never match.
        guard fields.contains(where: {
            $0.contains("*") || $0.contains("/") || $0.contains("-") || $0.contains(",")
        }) else { return nil }
        let bounds: [ClosedRange<Int>] = [0...59, 0...23, 1...31, 1...12, 0...7]
        for (field, range) in zip(fields, bounds) where !isValidCronField(field, bounds: range) {
            return nil
        }
        return .cron(expression: fields.joined(separator: " "), summary: summarizeCron(fields))
    }

    private static func isValidCronField(_ field: String, bounds: ClosedRange<Int>) -> Bool {
        guard !field.isEmpty, field.allSatisfy({ $0.isASCII && ($0.isNumber || "*/-,".contains($0)) }) else {
            return false
        }
        for part in field.split(separator: ",", omittingEmptySubsequences: false) {
            guard !part.isEmpty else { return false }
            let stepParts = part.split(separator: "/", omittingEmptySubsequences: false)
            guard (1...2).contains(stepParts.count) else { return false }
            if stepParts.count == 2 {
                guard let step = Int(stepParts[1]), step >= 1, step <= bounds.upperBound + 1 else { return false }
            }
            let base = stepParts[0]
            if base == "*" { continue }
            let rangeParts = base.split(separator: "-", omittingEmptySubsequences: false)
            if rangeParts.count == 1 {
                guard let value = Int(rangeParts[0]), bounds.contains(value) else { return false }
            } else if rangeParts.count == 2 {
                guard let lo = Int(rangeParts[0]), let hi = Int(rangeParts[1]),
                      bounds.contains(lo), bounds.contains(hi), lo <= hi else { return false }
            } else {
                return false
            }
        }
        return true
    }

    private static func summarizeCron(_ f: [String]) -> String {
        let (min, hour, dom, mon, dow) = (f[0], f[1], f[2], f[3], f[4])
        if min == "*", hour == "*", dom == "*", mon == "*", dow == "*" {
            return "Every minute"
        }
        if min.hasPrefix("*/"), hour == "*", dom == "*", mon == "*", dow == "*",
           let n = Int(min.dropFirst(2))
        {
            return n == 1 ? "Every minute" : "Every \(n) min"
        }
        if min == "0", hour.hasPrefix("*/"), dom == "*", mon == "*", dow == "*",
           let n = Int(hour.dropFirst(2))
        {
            return n == 1 ? "Every hour" : "Every \(n) hr"
        }
        if let minute = Int(min), let hourNum = Int(hour) {
            let timeStr = String(format: "%02d:%02d", hourNum, minute)
            if dom == "*", mon == "*" {
                switch dow {
                case "*": return "Daily at \(timeStr)"
                case "1-5": return "Weekdays at \(timeStr)"
                case "0,6", "6,0", "6-7": return "Weekends at \(timeStr)"
                default: return "At \(timeStr) (day \(dow))"
                }
            }
            if mon == "*", dow == "*" {
                return "Day \(dom) of month at \(timeStr)"
            }
        }
        if let minute = Int(min), hour == "*", dom == "*", mon == "*", dow == "*" {
            return String(format: "Hourly at :%02d", minute)
        }
        return "Scheduled cron job"
    }

    // MARK: - Cryptographic Checksums (`SHA-256`, `SHA-512`, SRI)

    static func parseChecksum(_ text: String) -> ShortTextSpecimen? {
        guard !text.contains(where: \.isWhitespace) else { return nil }
        let lower = text.lowercased()
        if lower.hasPrefix("sha256:") {
            let body = String(text.dropFirst("sha256:".count))
            guard body.count == 64, isHex(body) else { return nil }
            return .checksum(algorithm: "SHA-256", prefix: String(body.prefix(8)), suffix: String(body.suffix(8)))
        }
        if lower.hasPrefix("sha512:") {
            let body = String(text.dropFirst("sha512:".count))
            guard body.count == 128, isHex(body) else { return nil }
            return .checksum(algorithm: "SHA-512", prefix: String(body.prefix(8)), suffix: String(body.suffix(8)))
        }
        if lower.hasPrefix("sha256-") || lower.hasPrefix("sha384-") || lower.hasPrefix("sha512-") {
            let algo = String(text.prefix(6)).uppercased().replacingOccurrences(of: "SHA", with: "SHA-")
            let body = String(text.dropFirst(7))
            guard body.count >= 40, body.count <= 96,
                  body.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "+/=".contains($0)) }) else
            {
                return nil
            }
            return .checksum(algorithm: "SRI \(algo)", prefix: String(body.prefix(8)), suffix: String(body.suffix(8)))
        }
        if text.count == 64, isLowercaseHexWithMix(text) {
            return .checksum(algorithm: "SHA-256", prefix: String(text.prefix(8)), suffix: String(text.suffix(8)))
        }
        return nil
    }

    private static func isHex(_ s: String) -> Bool {
        s.allSatisfy { $0.isASCII && $0.isHexDigit }
    }

    private static func isLowercaseHexWithMix(_ s: String) -> Bool {
        var hasDigit = false
        var hasLetter = false
        for scalar in s.unicodeScalars {
            if (0x30...0x39).contains(scalar.value) {
                hasDigit = true
            } else if (0x61...0x66).contains(scalar.value) {
                hasLetter = true
            } else {
                return false
            }
        }
        return hasDigit && hasLetter
    }
}
