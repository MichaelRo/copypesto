// SPDX-License-Identifier: MIT
import Foundation

public struct LinkDisplay: Equatable, Sendable {
    public let host: String
    public let rest: String

    public init(host: String, rest: String) {
        self.host = host
        self.rest = rest
    }

    /// The host the address really goes to, read by `URLComponents` and never from a page's own name for itself, and
    /// the port and path after it, cut at `restLimit`. The query and fragment are never shown: a magic-link or reset
    /// token
    /// lives there, and the old card showed no address at all. User info (`paypal.com@evil.example`) is dropped, so the
    /// host shown
    /// is the one a click reaches. An address typed without a scheme is read as a network-path reference
    /// (`//host/path`),
    /// so nothing here builds a URL to open. Nil when there is no host to lead with (mailto:, file:, text that is not
    /// one link).
    public static func parse(_ text: String) -> LinkDisplay? {
        let key = scrubbedMemoKey(text)
        guard !key.isEmpty else { return nil }
        return memo.value(for: key) { read(key) }
    }

    /// The name a page gives itself, when its address bears it out: `GitHub` at github.com, `BBC News` at bbc.co.uk.
    /// Any other name would let a page pass for a site it is not, so the host stands in its place.
    public static func siteName(_ claimed: String?, of address: String) -> String? {
        guard let host = parse(address)?.host else { return nil }
        guard let claimed, let label = registeredLabel(of: host) else { return host }
        let words = claimed.lowercased().components(separatedBy: CharacterSet.alphanumerics.inverted)
        return words.contains(label) || words.joined() == label ? claimed : host
    }

    private static let countrySecondLevels: Set = [
        "ac", "co", "com", "edu", "go", "gob", "gov", "gouv", "ltd", "mil", "muni", "ne", "net", "nhs", "or", "org",
        "plc"
    ]

    /// `github` of www.github.com and `bbc` of www.bbc.co.uk, where `co` belongs to the country's ending.
    private static func registeredLabel(of host: String) -> String? {
        let labels = host.lowercased().split(separator: ".")
        guard labels.count > 1 else { return nil }
        let isSharedEnding = labels.count > 2 && labels[labels.count - 1].count == 2
            && countrySecondLevels.contains(String(labels[labels.count - 2]))
        return labels[labels.count - (isSharedEnding ? 3 : 2)].replacingOccurrences(of: "-", with: "")
    }

    public static let restLimit = 80
    private static let memo = StringMemo<LinkDisplay?>(capacity: 256)

    public static func clearCache() {
        memo.clear()
    }

    private static let slackThreadParamRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"(?:^|&)thread_ts=\d{10}\.\d{6}(?:&|$)"#
    )

    /// Detects a Slack thread-reply permalink (`?thread_ts=1798060541.314909`) BEFORE query stripping, returning only
    /// a single `Bool` exclusively for `*.slack.com` hosts so raw query strings never enter any RAM cache.
    public static func isSlackThread(in rawText: String) -> Bool {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let qIdx = trimmed.firstIndex(of: "?"),
              trimmed[..<qIdx].lowercased().contains(".slack.com/") else { return false }
        let afterQ = trimmed[trimmed.index(after: qIdx)...]
        let query = afterQ.firstIndex(of: "#").map { String(afterQ[..<$0]) } ?? String(afterQ)
        guard let regex = slackThreadParamRegex else { return false }
        return regex.firstMatch(in: query, range: NSRange(query.startIndex..., in: query)) != nil
    }

    /// Strips query strings (`?token=`, `?pwd=`), fragments, and `userinfo@` BEFORE memo lookup so sensitive tokens in
    /// magic links or password-reset URLs never reside as plaintext dictionary keys in RAM.
    private static func scrubbedMemoKey(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains(where: \.isWhitespace) else { return "" }
        let beforeQuery = trimmed.firstIndex(where: { $0 == "?" || $0 == "#" }).map { String(trimmed[..<$0]) }
            ?? trimmed
        guard !beforeQuery.isEmpty else { return "" }
        if let schemeEnd = beforeQuery.range(of: "://") {
            let scheme = beforeQuery[..<schemeEnd.upperBound]
            let remainder = String(beforeQuery[schemeEnd.upperBound...])
            return String(scheme) + stripUserInfo(in: remainder)
        }
        if beforeQuery.hasPrefix("//") {
            return "//" + stripUserInfo(in: String(beforeQuery.dropFirst(2)))
        }
        // Scheme-less strings containing `:` (e.g. `mailto:`, `file:`, `user:pass@host`) never parse as host-first
        // links; return `""` so credentials never enter `LinkDisplay.memo`.
        return beforeQuery.contains(":") ? "" : beforeQuery
    }

    private static func stripUserInfo(in authorityAndPath: String) -> String {
        let slash = authorityAndPath.firstIndex(of: "/") ?? authorityAndPath.endIndex
        let authority = authorityAndPath[..<slash]
        guard let at = authority.lastIndex(of: "@") else { return authorityAndPath }
        return String(authorityAndPath[authorityAndPath.index(after: at)...])
    }

    private static func read(_ text: String) -> LinkDisplay? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains(where: \.isWhitespace) else { return nil }
        var components = URLComponents(string: trimmed)
        if components?.host?.isEmpty ?? true, !trimmed.contains(":") {
            components = URLComponents(string: "//" + trimmed)
            guard components?.host?.contains(".") == true else { return nil }
        }
        guard let components,
              let rawUnicodeHost = components.host?.lowercased(), !rawUnicodeHost.isEmpty else { return nil }
        let rawASCIIHost = Self.canonicalASCIIHost(from: components, fallback: rawUnicodeHost)
        var host = safeDisplayHost(asciiHost: rawASCIIHost, unicodeHost: rawUnicodeHost)
        if host.contains(":"), !host.hasPrefix("[") { host = "[\(host)]" }
        if let port = components.port { host += ":\(port)" }
        let rawPath = components.path != "/" ? DisplayTextSanitizer.stripBidiOverrides(components.path) : ""
        var rest = rawPath
        if rest.count > restLimit { rest = String(rest.prefix(restLimit - 1)) + "\u{2026}" }
        return LinkDisplay(host: host, rest: rest)
    }

    /// Extracts the RFC 3492 ASCII punycode host from Foundation's WHATWG URL serialization (`URLComponents.host`
    /// decodes `xn--` labels to Unicode, whereas `URL.absoluteString` always normalizes IDN hosts to ASCII punycode).
    private static func canonicalASCIIHost(from components: URLComponents, fallback: String) -> String {
        var normalized = URLComponents()
        normalized.scheme = components.scheme ?? "https"
        normalized.host = components.host
        guard let abs = normalized.url?.absoluteString,
              let schemeEnd = abs.range(of: "://") else { return fallback }
        let afterScheme = abs[schemeEnd.upperBound...]
        let end = afterScheme.firstIndex(where: { $0 == "/" || $0 == "?" || $0 == "#" }) ?? afterScheme.endIndex
        let authority = String(afterScheme[..<end]).lowercased()
        return authority.isEmpty ? fallback : authority
    }

    /// Displays an IDN label in ASCII `xn--` punycode whenever it could spoof Latin lookalikes (Cyrillic, Greek,
    /// Cherokee, Armenian, mixed scripts, IPA/format scalars, or combining marks). Allows Unicode only for clean
    /// single-script labels in Latin-1 (`münchen.de`), Hebrew, Arabic, CJK/Kana, or Hangul.
    static func safeDisplayHost(asciiHost: String, unicodeHost: String) -> String {
        let asciiLabels = asciiHost.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        let unicodeLabels = unicodeHost.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        guard asciiLabels.count == unicodeLabels.count else {
            return DisplayTextSanitizer.stripBidiOverrides(asciiHost)
        }
        return zip(asciiLabels, unicodeLabels).map { ascii, unicode in
            guard ascii != unicode || ascii.hasPrefix("xn--") else { return ascii }
            return isSafeUnicodeHostLabel(unicode) ? unicode : ascii
        }.joined(separator: ".")
    }

    private enum LabelScript: Equatable {
        case latinBasic, hebrew, arabic, cjk, hangul, unsafe
    }

    private static func isSafeUnicodeHostLabel(_ label: String) -> Bool {
        guard !label.isEmpty else { return false }
        var script: LabelScript?
        for scalar in label.unicodeScalars {
            let value = scalar.value
            if value == 0x002D || (0x0030...0x0039).contains(value) { continue }
            let cat = scalar.properties.generalCategory
            if cat == .control || cat == .format || cat == .privateUse || cat == .surrogate
                || cat == .nonspacingMark || cat == .enclosingMark || cat == .spacingMark
            {
                return false
            }
            let current = hostScript(of: value)
            guard current != .unsafe else { return false }
            if let existing = script {
                if existing != current { return false }
            } else {
                script = current
            }
        }
        return script != nil
    }

    private static func hostScript(of value: UInt32) -> LabelScript {
        if (0x0061...0x007A).contains(value) || (0x0041...0x005A).contains(value)
            || ((0x00C0...0x00FF).contains(value) && value != 0x00D7 && value != 0x00F7)
        {
            return .latinBasic
        }
        if (0x05D0...0x05EA).contains(value) { return .hebrew }
        if (0x0620...0x064A).contains(value) || (0x066E...0x06D3).contains(value) { return .arabic }
        if (0x3040...0x30FF).contains(value) || (0x4E00...0x9FFF).contains(value) || (0x3400...0x4DBF).contains(value) {
            return .cjk
        }
        if (0xAC00...0xD7AF).contains(value) || (0x1100...0x11FF).contains(value) { return .hangul }
        return .unsafe
    }

    /// Fixed sizes by length: the headline size up to 24 characters of host, the smaller step beyond.
    public static func hostPoints(forLength length: Int) -> Double {
        length <= CardTreatment.headlineLimit ? CardTreatment.headlinePoints : CardTreatment.secondaryPoints
    }

    private static let roomyBudget = 90.0
    private static let gapBetweenHostAndPath = 4.0

    /// The host stays on one line and shrinks to this fraction of its size before it is cut: the smallest drawn host
    /// (the 18 pt step on a Small card, 0.85) is then 10.7 pt, above the 10 pt floor.
    public static let hostMinimumScale = 0.7

    /// Lines for the path in what the one-line host leaves, up to 3 on a roomy card and 2 on a small one.
    public static func pathLineLimit(hostPoints: Double, pathPoints: Double, heightBudget: Double) -> Int {
        let roomy = heightBudget >= roomyBudget
        let left = heightBudget - hostPoints * CardTreatment.lineHeightFactor - gapBetweenHostAndPath
        return min(max(Int(left / (pathPoints * CardTreatment.lineHeightFactor)), 0), roomy ? 3 : 2)
    }
}
