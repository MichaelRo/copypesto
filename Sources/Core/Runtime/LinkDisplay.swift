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
        guard let components, var host = components.host?.lowercased(), !host.isEmpty else { return nil }
        if host.contains(":"), !host.hasPrefix("[") { host = "[\(host)]" }
        if let port = components.port { host += ":\(port)" }
        var rest = components.path != "/" ? components.path : ""
        if rest.count > restLimit { rest = String(rest.prefix(restLimit - 1)) + "\u{2026}" }
        return LinkDisplay(host: host, rest: rest)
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
