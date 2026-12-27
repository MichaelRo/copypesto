// SPDX-License-Identifier: MIT
import Foundation

/// Zero-network deterministic smart URL anatomy (C5). Defensively strips userinfo (`user@host`), query strings,
/// fragments, and control/bidi scalars so anti-spoofing and token stripping hold even if called directly.
public enum LinkShape: Equatable, Sendable {
    case repository(host: String, owner: String, repo: String, detail: String?)
    case localhost(host: String, port: String?, path: String?)
    case mapPlace(provider: String, place: String)
    case workspaceDoc(provider: String, title: String?, breadcrumb: String?)
    case breadcrumb(host: String, segments: [String])

    /// SF Symbol name for the link's semantic shape when no favicon is available.
    public var symbolName: String {
        switch self {
        case .repository: "chevron.left.forwardslash.chevron.right"
        case .localhost: "terminal"
        case .mapPlace: "map"
        case .workspaceDoc: "doc.text"
        case .breadcrumb: "globe"
        }
    }

    public static func parse(host: String, path: String) -> LinkShape {
        // Defense-in-depth: drop any userinfo prefix on host and any query/fragment suffix on path.
        let safeHostRaw = host.split(separator: "@").last.map(String.init) ?? host
        let lowerHost = sanitizeDisplay(safeHostRaw).lowercased()
        let (bareHost, port) = splitHostAndPort(lowerHost)

        let pathWithoutQuery = path.split(whereSeparator: { $0 == "?" || $0 == "#" }).first.map(String.init) ?? ""
        let segments = pathWithoutQuery.split(separator: "/").map { sanitizeDisplay(String($0)) }.filter { !$0.isEmpty }

        // 1. Local development hosts (`localhost:5173`, `127.0.0.1:8080`, `[::1]:3000`, `*.local`).
        if bareHost == "localhost" || bareHost == "127.0.0.1" || bareHost == "0.0.0.0"
            || bareHost == "[::1]" || bareHost.hasSuffix(".local")
        {
            let cleanPath = segments.isEmpty ? nil : "/" + segments.prefix(3).joined(separator: "/")
            return .localhost(host: bareHost, port: port, path: cleanPath)
        }

        // 2. GitHub / GitLab repositories, PRs, issues, commits, releases.
        if bareHost == "github.com" || bareHost == "www.github.com" || bareHost == "gitlab.com" {
            if let repoShape = parseRepository(host: bareHost, segments: segments) {
                return repoShape
            }
        }

        // 3. Maps places (`google.com/maps/place/<PlaceName>`, `*.google.com/maps/place/...`, `maps.apple.com`).
        let isGoogleHost = bareHost == "google.com" || bareHost.hasSuffix(".google.com")
        if (isGoogleHost && segments.first == "maps") || bareHost == "maps.apple.com" {
            if let placeIdx = segments.firstIndex(of: "place"), segments.indices.contains(placeIdx + 1) {
                let rawPlace = segments[placeIdx + 1].replacingOccurrences(of: "+", with: " ")
                let decoded = sanitizeDisplay(rawPlace.removingPercentEncoding ?? rawPlace)
                if !decoded.isEmpty {
                    let provider = bareHost == "maps.apple.com" ? "Apple Maps" : "Google Maps"
                    return .mapPlace(provider: provider, place: decoded)
                }
            }
        }

        // 4. Workspace docs (Figma, Linear, Notion, Google Docs/Sheets/Slides) — scrub opaque ID hashes.
        if let doc = parseWorkspaceDoc(host: bareHost, segments: segments) {
            return doc
        }

        // 5. Default clean breadcrumb (drop `www.` prefix, keep up to 3 readable segments).
        let displayHost = lowerHost.hasPrefix("www.") ? String(lowerHost.dropFirst(4)) : lowerHost
        return .breadcrumb(host: displayHost, segments: Array(segments.prefix(3)))
    }

    private static func splitHostAndPort(_ lowerHost: String) -> (host: String, port: String?) {
        if lowerHost.hasPrefix("["), let closeBracket = lowerHost.firstIndex(of: "]") {
            let hostPart = String(lowerHost[...closeBracket])
            let rest = lowerHost[lowerHost.index(after: closeBracket)...]
            if rest.hasPrefix(":") {
                let portPart = String(rest.dropFirst())
                return (hostPart, portPart.isEmpty ? nil : portPart)
            }
            return (hostPart, nil)
        }
        guard let colon = lowerHost.lastIndex(of: ":") else { return (lowerHost, nil) }
        let hostPart = String(lowerHost[..<colon])
        let portPart = String(lowerHost[lowerHost.index(after: colon)...])
        return (hostPart, portPart.isEmpty ? nil : portPart)
    }

    private static func parseRepository(host: String, segments: [String]) -> LinkShape? {
        let reserved: Set = [
            "settings", "notifications", "explore", "marketplace", "sponsors", "login", "signup", "features", "pricing"
        ]
        guard segments.count >= 2, !reserved.contains(segments[0].lowercased()) else { return nil }
        let owner = segments[0]
        let repo = segments[1]
        var detail: String?
        if segments.count >= 4 {
            switch segments[2] {
            case "pull": detail = "PR #\(segments[3])"
            case "issues": detail = "Issue #\(segments[3])"
            case "commit": detail = "Commit \(segments[3].prefix(7))"
            case "releases" where segments[3] == "tag" && segments.count >= 5:
                detail = "Release \(segments[4])"
            case "tree", "blob":
                detail = segments.dropFirst(3).prefix(2).joined(separator: "/")
            default:
                detail = segments.dropFirst(2).prefix(2).joined(separator: "/")
            }
        } else if segments.count == 3 {
            detail = segments[2]
        }
        return .repository(
            host: host.replacingOccurrences(of: "www.", with: ""),
            owner: owner,
            repo: repo,
            detail: detail
        )
    }

    private static func parseWorkspaceDoc(host: String, segments: [String]) -> LinkShape? {
        if host == "figma.com" || host == "www.figma.com" {
            let title = segments.count >= 3 ? humanizeSlug(segments[2]) : nil
            let kind = segments.first.map(\.capitalized)
            return .workspaceDoc(provider: "Figma", title: title, breadcrumb: kind)
        }
        if host == "linear.app" {
            if segments.count >= 3, segments[1] == "issue" {
                let title = segments.count >= 4 ? humanizeSlug(segments[3]) : nil
                return .workspaceDoc(provider: "Linear", title: title ?? segments[2], breadcrumb: segments[2])
            }
            return .workspaceDoc(provider: "Linear", title: segments.first?.capitalized, breadcrumb: nil)
        }
        if host == "docs.google.com", let kind = segments.first {
            let provider = switch kind {
            case "document": "Google Docs"
            case "spreadsheets": "Google Sheets"
            case "presentation": "Google Slides"
            case "forms": "Google Forms"
            default: "Google Docs"
            }
            return .workspaceDoc(provider: provider, title: nil, breadcrumb: nil)
        }
        if host == "notion.so" || host == "www.notion.so" || host.hasSuffix(".notion.site") {
            let candidate = segments.last.flatMap(stripNotionID)
            return .workspaceDoc(provider: "Notion", title: candidate, breadcrumb: nil)
        }
        return nil
    }

    private static func humanizeSlug(_ raw: String) -> String? {
        let decoded = (raw.removingPercentEncoding ?? raw)
            .replacingOccurrences(of: "-", with: " ")
            .replacingOccurrences(of: "_", with: " ")
        let clean = sanitizeDisplay(decoded)
        guard !clean.isEmpty, !looksOpaqueID(clean) else { return nil }
        return clean
    }

    private static func stripNotionID(_ segment: String) -> String? {
        let parts = segment.split(separator: "-")
        guard let last = parts.last, last.count == 32, last.allSatisfy(\.isHexDigit) else {
            return humanizeSlug(segment)
        }
        let stem = parts.dropLast().joined(separator: "-")
        return stem.isEmpty ? nil : humanizeSlug(stem)
    }

    private static func looksOpaqueID(_ text: String) -> Bool {
        text.count >= 16 && !text.contains(" ") && text.allSatisfy { $0.isLetter || $0.isNumber }
    }

    /// Strips control and format (including bidi override) Unicode scalars, collapses whitespace, and caps length.
    private static func sanitizeDisplay(_ value: String, maxCharacters: Int = 64) -> String {
        var scalars = String.UnicodeScalarView()
        scalars.reserveCapacity(min(value.unicodeScalars.count, maxCharacters))
        var pendingSpace = false
        for scalar in value.unicodeScalars {
            let category = scalar.properties.generalCategory
            if category == .control || category == .format || category == .privateUse || category == .surrogate {
                continue
            }
            if scalar.properties.isWhitespace {
                if !scalars.isEmpty { pendingSpace = true }
                continue
            }
            if pendingSpace {
                scalars.append(" ")
                pendingSpace = false
            }
            scalars.append(scalar)
        }
        let cleaned = String(scalars)
        guard cleaned.count > maxCharacters else { return cleaned }
        return String(cleaned.prefix(maxCharacters - 1)) + "\u{2026}"
    }
}
