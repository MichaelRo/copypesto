// SPDX-License-Identifier: MIT
import Foundation

/// Hosts and challenge paths that Pesto never fetches over the network for automated previews or image upgrades.
/// Cookieless background fetches against search engines and Google surfaces trigger IP-level CAPTCHAs.
public enum SearchEngineHosts {
    private static let googleCountryHostRegex = try? NSRegularExpression(
        pattern: #"^(?:[a-z0-9-]+\.)*google\.(?:com|[a-z]{2,3}(?:\.[a-z]{2})?)$"#,
        options: [.caseInsensitive]
    )

    private static let googleRelatedSuffixes = [
        "g.co", "goo.gl", "g.page", "search.app", "forms.gle",
        "gstatic.com", "googleusercontent.com", "googleapis.com",
        "googleadservices.com", "googlesyndication.com", "doubleclick.net",
        "ampproject.org", "ggpht.com"
    ]

    private static let otherSearchSuffixes = [
        "bing.com", "duckduckgo.com", "search.yahoo.com", "yandex.com", "yandex.ru", "ya.ru"
    ]

    public static func isGoogleHost(_ rawHost: String) -> Bool {
        let host = normalizedHost(rawHost)
        guard !host.isEmpty else { return false }
        if host == "google" || host.hasSuffix(".google") { return true }
        if matchesAnySuffix(host, suffixes: googleRelatedSuffixes) { return true }
        guard let regex = googleCountryHostRegex else {
            return host == "google.com" || host.hasSuffix(".google.com")
        }
        let range = NSRange(host.startIndex..., in: host)
        return regex.firstMatch(in: host, range: range) != nil
    }

    public static func isSearchEngineHost(_ rawHost: String) -> Bool {
        let host = normalizedHost(rawHost)
        guard !host.isEmpty else { return false }
        return isGoogleHost(host) || matchesAnySuffix(host, suffixes: otherSearchSuffixes)
    }

    public static func isCaptchaOrChallengeURL(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        let path = url.path.lowercased()
        if isGoogleHost(host), path == "/sorry" || path.hasPrefix("/sorry/") {
            return true
        }
        if path.hasPrefix("/cdn-cgi/challenge-platform") || path.hasPrefix("/cdn-cgi/l/chk_") {
            return true
        }
        return false
    }

    public static func forbidsAutomatedNetworkFetch(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased(), !host.isEmpty else { return false }
        return isSearchEngineHost(host) || isCaptchaOrChallengeURL(url)
    }

    private static func normalizedHost(_ rawHost: String) -> String {
        var host = rawHost.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        while host.hasSuffix(".") {
            host.removeLast()
        }
        return host
    }

    private static func matchesAnySuffix(_ host: String, suffixes: [String]) -> Bool {
        suffixes.contains { host == $0 || host.hasSuffix("." + $0) }
    }
}
