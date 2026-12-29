// SPDX-License-Identifier: MIT
import Foundation

/// Zero-network deterministic smart URL anatomy (C5). Defensively strips userinfo (`user@host`), query strings,
/// fragments, and control/bidi scalars so anti-spoofing and token stripping hold even if called directly.
public enum LinkShape: Equatable, Sendable {
    case repository(host: String, owner: String, repo: String, detail: String?)
    case localhost(host: String, port: String?, path: String?)
    case mapPlace(provider: String, place: String)
    case meeting(provider: String, host: String, roomCode: String)
    case mediaLink(provider: String, host: String, detail: String?, itemHint: String? = nil)
    case slackLink(workspace: String, channelID: String?, detail: String?, messageTimestamp: TimeInterval?)
    case workspaceDoc(provider: String, title: String?, breadcrumb: String?)
    case breadcrumb(host: String, segments: [String])

    /// SF Symbol name for the link's semantic shape when no favicon is available.
    public var symbolName: String {
        switch self {
        case .repository: "chevron.left.forwardslash.chevron.right"
        case .localhost: "terminal"
        case .mapPlace: "map"
        case .meeting: "video"
        case let .mediaLink(provider, _, _, _):
            switch provider {
            case "Spotify", "Apple Music": "music.note"
            case "Apple Podcasts": "mic"
            case "YouTube", "Vimeo", "TikTok": "play.rectangle"
            case "WhatsApp", "Telegram", "Messenger", "Slack", "Discord", "Reddit":
                "bubble.left.and.bubble.right"
            case "App Store", "Amazon": "bag"
            case "X", "Instagram", "LinkedIn", "Facebook", "Threads", "Bluesky": "at"
            default: "play.rectangle"
            }
        case .slackLink:
            "bubble.left.and.bubble.right"
        case let .workspaceDoc(provider, _, _):
            switch provider {
            case "Wikipedia": "book.closed"
            case "Claude", "ChatGPT", "Gemini", "Perplexity": "sparkles"
            case "Stack Overflow", "Super User", "Server Fault", "Ask Ubuntu": "questionmark.bubble"
            case "Google Drive", "Dropbox": "folder"
            case "npm", "PyPI", "crates.io": "shippingbox"
            default: "doc.text"
            }
        case .breadcrumb: "globe"
        }
    }

    /// Provider display label rendered on the card face, indexed into non-secret search haystacks so typing a visible
    /// label like `"YouTube"`, `"Apple Music"`, `"Zoom"`, `"Jira"`, or `"WhatsApp"` finds the clip.
    public var searchableProvider: String? {
        switch self {
        case let .repository(host, _, _, _):
            if host == "gitlab.com" {
                "GitLab"
            } else if host == "swiftpackageindex.com" {
                "Swift Package Index"
            } else {
                "GitHub"
            }
        case .localhost:
            nil
        case .slackLink:
            "Slack"
        case let .mapPlace(provider, _),
             let .meeting(provider, _, _),
             let .mediaLink(provider, _, _, _),
             let .workspaceDoc(provider, _, _):
            provider
        case .breadcrumb:
            nil
        }
    }

    public static func parse(host: String, path: String, isSlackThread: Bool = false) -> LinkShape {
        // Defense-in-depth: drop any userinfo prefix on host (omittingEmptySubsequences: false catches trailing '@').
        let safeHostRaw = host.split(separator: "@", omittingEmptySubsequences: false).last.map(String.init) ?? host
        let lowerHost = sanitizeDisplay(safeHostRaw).lowercased()
        let (bareHost, port) = splitHostAndPort(lowerHost)

        let pathWithoutQuery = path.split(whereSeparator: { $0 == "?" || $0 == "#" }).first.map(String.init) ?? ""
        let segments = pathWithoutQuery.split(separator: "/").map { sanitizeDisplay(String($0)) }.filter { !$0.isEmpty }

        // 1. Local development hosts (`localhost:5173`, `127.0.0.1:8080`, `[::1]:3000`, `*.local`).
        if bareHost == "localhost" || bareHost == "127.0.0.1" || bareHost == "0.0.0.0"
            || bareHost == "[::1]" || hasSubdomainSuffix(bareHost, ".local")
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

        // 3. Maps places, directions, and coordinate pins (`google.com/maps/...`, `maps.apple.com/place/...`).
        if let mapShape = parseGoogleOrAppleMaps(host: bareHost, segments: segments) {
            return mapShape
        }

        // 4. Meeting links (Zoom, Google Meet, Microsoft Teams) — query strings (`?pwd=`) already stripped above.
        if let meeting = parseMeeting(host: bareHost, segments: segments) {
            return meeting
        }

        // 5. Workspace docs (Figma, Linear, Jira, Notion, Google Docs/Sheets/Slides) — scrub opaque ID hashes.
        if let doc = parseWorkspaceDoc(host: bareHost, segments: segments) {
            return doc
        }

        // 6. Media, social/messaging, and extended providers (Reddit, App Store, Slack, Wikipedia, Amazon,
        //    Stack Overflow, Discord, AI chats, Drive/Dropbox, Messenger, package registries, Substack/Medium,
        //    Apple Podcasts, Threads/Bluesky, Obsidian Publish) — query/tracking/opaque params stay stripped.
        if let media = parseMediaLink(host: bareHost, segments: segments, rawPath: path) {
            return media
        }
        if let social = parseSocialOrMessagingLink(host: bareHost, segments: segments) {
            return social
        }
        if let extended = parseExtendedLink(host: bareHost, segments: segments, isSlackThread: isSlackThread) {
            return extended
        }

        // 7. Default clean breadcrumb (drop `www.` prefix, keep up to 3 readable segments).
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

    static func hasSubdomainSuffix(_ host: String, _ suffix: String) -> Bool {
        host.count > suffix.count && host.hasSuffix(suffix)
    }

    private static func parseMeeting(host: String, segments: [String]) -> LinkShape? {
        if host == "zoom.us" || hasSubdomainSuffix(host, ".zoom.us") {
            if segments.count >= 2, segments[0] == "j" || segments[0] == "w" {
                let digits = segments[1].filter(\.isNumber)
                if (9...11).contains(digits.count) {
                    return .meeting(provider: "Zoom", host: host, roomCode: formatZoomID(digits))
                }
            } else if segments.count >= 2, segments[0] == "my" {
                return .meeting(provider: "Zoom", host: host, roomCode: segments[1])
            }
        }
        if host == "meet.google.com", let code = segments.first, isGoogleMeetCode(code) {
            return .meeting(provider: "Google Meet", host: host, roomCode: code.lowercased())
        }
        if host == "teams.microsoft.com" || host == "teams.live.com" {
            if segments.contains("meetup-join") || segments.first == "meet" {
                return .meeting(provider: "Teams", host: host, roomCode: "Meeting")
            }
        }
        return nil
    }

    private static func isGoogleMeetCode(_ code: String) -> Bool {
        let parts = code.split(separator: "-", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].count == 3, parts[1].count == 4, parts[2].count == 3 else {
            return false
        }
        return parts.allSatisfy { part in
            part.allSatisfy { $0.isASCII && $0.isLetter }
        }
    }

    private static func formatZoomID(_ digits: String) -> String {
        let chars = Array(digits)
        if chars.count == 11 {
            return "\(String(chars[0..<3])) \(String(chars[3..<7])) \(String(chars[7..<11]))"
        }
        if chars.count == 10 {
            return "\(String(chars[0..<3])) \(String(chars[3..<6])) \(String(chars[6..<10]))"
        }
        return "\(String(chars[0..<3])) \(String(chars[3..<6])) \(String(chars[6...]))"
    }

    private static let youtubeDetails: [String: String] = [
        "shorts": "Short", "playlist": "Playlist", "live": "Live"
    ]
    private static let spotifyDetails: [String: String] = [
        "track": "Track", "album": "Album", "playlist": "Playlist",
        "episode": "Episode", "show": "Podcast", "artist": "Artist"
    ]

    private static func parseMediaLink(host: String, segments: [String], rawPath: String) -> LinkShape? {
        let displayHost = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        if displayHost == "youtube.com" || displayHost == "youtu.be" || displayHost == "m.youtube.com" {
            return parseYouTubeLink(displayHost: displayHost, segments: segments, rawPath: rawPath)
        }
        if displayHost == "open.spotify.com" {
            let kind = segments.first.flatMap { spotifyDetails[$0] }
            let hint = segments.count >= 2 ? sanitizeMediaID(segments[1], prefix: segments[0]) : nil
            return .mediaLink(provider: "Spotify", host: displayHost, detail: kind, itemHint: hint)
        }
        if displayHost == "vimeo.com" {
            let hint = segments.first.flatMap { seg in
                seg.allSatisfy(\.isNumber) && !seg.isEmpty ? "#\(seg.prefix(12))" : nil
            }
            return .mediaLink(provider: "Vimeo", host: displayHost, detail: nil, itemHint: hint)
        }
        return nil
    }

    private static func parseYouTubeLink(displayHost: String, segments: [String], rawPath: String) -> LinkShape {
        if let first = segments.first, first.hasPrefix("@"), first.count >= 2 {
            return .mediaLink(provider: "YouTube", host: displayHost, detail: "Channel", itemHint: first)
        }
        if displayHost == "youtu.be", let id = segments.first.flatMap({ sanitizeMediaID($0) }) {
            return .mediaLink(provider: "YouTube", host: displayHost, detail: "Video", itemHint: id)
        }
        let kind = segments.first.flatMap { youtubeDetails[$0] }
        if kind != nil, segments.count >= 2, let id = sanitizeMediaID(segments[1]) {
            return .mediaLink(provider: "YouTube", host: displayHost, detail: kind, itemHint: id)
        }
        if segments.first == "watch", let vid = extractYouTubeVideoID(from: rawPath) {
            return .mediaLink(provider: "YouTube", host: displayHost, detail: "Video", itemHint: vid)
        }
        return .mediaLink(provider: "YouTube", host: displayHost, detail: kind, itemHint: nil)
    }

    /// Reads strictly the public `v` query parameter (`[A-Za-z0-9_-]{6,16}`), ignoring all tracking params (`si=`,
    /// etc.).
    private static func extractYouTubeVideoID(from rawPath: String) -> String? {
        guard let qIndex = rawPath.firstIndex(of: "?") else { return nil }
        let query = rawPath[rawPath.index(after: qIndex)...].split(separator: "#").first ?? ""
        for param in query.split(separator: "&") {
            let pair = param.split(separator: "=", maxSplits: 1)
            if pair.count == 2, pair[0] == "v", let id = sanitizeMediaID(String(pair[1])) {
                return id
            }
        }
        return nil
    }

    private static func sanitizeMediaID(_ raw: String, prefix: String? = nil) -> String? {
        let clean = sanitizeDisplay(raw, maxCharacters: 24)
        guard (6...24).contains(clean.count),
              clean.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "_" || $0 == "-") }) else
        {
            return nil
        }
        let clipped = clean.count > 12 ? String(clean.prefix(11)) + "\u{2026}" : clean
        return prefix.map { "\($0)/\(clipped)" } ?? clipped
    }

    private static func parseWorkspaceDoc(host: String, segments: [String]) -> LinkShape? {
        if hasSubdomainSuffix(host, ".atlassian.net"), segments.count >= 2, segments[0] == "browse" {
            let key = segments[1].uppercased()
            if key.contains("-"), key.count <= 20 {
                return .workspaceDoc(provider: "Jira", title: key, breadcrumb: host)
            }
        }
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
        if host == "notion.so" || host == "www.notion.so" || hasSubdomainSuffix(host, ".notion.site") {
            let candidate = segments.last.flatMap(stripNotionID)
            return .workspaceDoc(provider: "Notion", title: candidate, breadcrumb: nil)
        }
        return nil
    }

    static func humanizeSlug(_ raw: String) -> String? {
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

    static func looksOpaqueID(_ text: String) -> Bool {
        text.count >= 16 && !text.contains(" ") && text.allSatisfy { $0.isLetter || $0.isNumber }
    }

    /// Strips control and format (including bidi override) Unicode scalars, collapses whitespace, and caps length.
    static func sanitizeDisplay(_ value: String, maxCharacters: Int = 64) -> String {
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

private extension LinkShape {
    static let appleMusicDetails: [String: String] = [
        "album": "Album", "song": "Song", "playlist": "Playlist", "artist": "Artist", "station": "Station"
    ]
    static let xReserved: Set<String> = [
        "home", "explore", "search", "notifications", "messages", "i", "settings", "compose", "login", "signup"
    ]
    static let instagramReserved: Set<String> = [
        "p", "reel", "reels", "stories", "explore", "accounts", "direct", "tv"
    ]

    static func parseSocialOrMessagingLink(host: String, segments: [String]) -> LinkShape? {
        let displayHost = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        switch displayHost {
        case "music.apple.com": return parseAppleMusicLink(displayHost: displayHost, segments: segments)
        case "x.com", "twitter.com", "mobile.twitter.com": return parseXLink(
                displayHost: displayHost,
                segments: segments
            )
        case "instagram.com", "m.instagram.com": return parseInstagramLink(displayHost: displayHost, segments: segments)
        case "tiktok.com", "m.tiktok.com", "vm.tiktok.com":
            return parseTikTokLink(displayHost: displayHost, segments: segments)
        case "linkedin.com", "m.linkedin.com": return parseLinkedInLink(displayHost: displayHost, segments: segments)
        case "t.me", "telegram.me": return parseTelegramLink(displayHost: displayHost, segments: segments)
        case "wa.me", "api.whatsapp.com", "chat.whatsapp.com", "whatsapp.com":
            return parseWhatsAppLink(displayHost: displayHost, segments: segments)
        case "facebook.com", "m.facebook.com", "fb.com":
            return parseFacebookLink(displayHost: displayHost, segments: segments)
        default: return nil
        }
    }

    static func parseAppleMusicLink(displayHost: String, segments: [String]) -> LinkShape {
        let rest = (segments.first?.count == 2 && segments.first?.allSatisfy(\.isLetter) == true)
            ? Array(segments.dropFirst())
            : segments
        let kind = rest.first.flatMap { appleMusicDetails[$0.lowercased()] }
        let hint = (kind != nil && rest.count >= 2) ? humanizeSlug(rest[1]) : nil
        return .mediaLink(provider: "Apple Music", host: displayHost, detail: kind, itemHint: hint)
    }

    static func parseXLink(displayHost: String, segments: [String]) -> LinkShape {
        guard let first = segments.first, !xReserved.contains(first.lowercased()) else {
            return .mediaLink(provider: "X", host: displayHost, detail: nil, itemHint: nil)
        }
        let detail = segments.count >= 2 && segments[1].lowercased() == "status" ? "Post" : "Profile"
        return .mediaLink(provider: "X", host: displayHost, detail: detail, itemHint: "@\(first)")
    }

    static func parseInstagramLink(displayHost: String, segments: [String]) -> LinkShape {
        guard let first = segments.first else {
            return .mediaLink(provider: "Instagram", host: displayHost, detail: nil, itemHint: nil)
        }
        switch first.lowercased() {
        case "p": return .mediaLink(provider: "Instagram", host: displayHost, detail: "Post", itemHint: nil)
        case "reel", "reels": return .mediaLink(provider: "Instagram", host: displayHost, detail: "Reel", itemHint: nil)
        case "stories" where segments.count >= 2:
            return .mediaLink(provider: "Instagram", host: displayHost, detail: "Story", itemHint: "@\(segments[1])")
        default:
            let hint = instagramReserved.contains(first.lowercased()) ? nil : "@\(first)"
            return .mediaLink(
                provider: "Instagram", host: displayHost, detail: hint != nil ? "Profile" : nil, itemHint: hint
            )
        }
    }

    static let telegramReserved: Set<String> = [
        "addstickers", "addtheme", "proxy", "socks", "iv", "share", "setlanguage", "boost"
    ]

    static func parseTikTokLink(displayHost: String, segments: [String]) -> LinkShape {
        let handle = segments.first { $0.hasPrefix("@") && $0.count >= 2 }
        let isVideo = segments.contains { $0.lowercased() == "video" }
        let detail = isVideo ? "Video" : (handle != nil ? "Profile" : nil)
        return .mediaLink(provider: "TikTok", host: displayHost, detail: detail, itemHint: handle)
    }

    static func parseLinkedInLink(displayHost: String, segments: [String]) -> LinkShape {
        let firstLower = segments.first?.lowercased()
        if segments.count >= 2, firstLower == "in" {
            return .mediaLink(
                provider: "LinkedIn", host: displayHost, detail: "Profile", itemHint: humanizeSlug(segments[1])
            )
        }
        if segments.count >= 2, firstLower == "company" {
            return .mediaLink(
                provider: "LinkedIn", host: displayHost, detail: "Company", itemHint: humanizeSlug(segments[1])
            )
        }
        let detail = (firstLower == "posts" || firstLower == "feed") ? "Post" : nil
        return .mediaLink(provider: "LinkedIn", host: displayHost, detail: detail, itemHint: nil)
    }

    static func parseTelegramLink(displayHost: String, segments: [String]) -> LinkShape {
        guard let first = segments.first else {
            return .mediaLink(provider: "Telegram", host: displayHost, detail: nil, itemHint: nil)
        }
        let lower = first.lowercased()
        if lower == "s", segments.count >= 2 {
            return parseTelegramLink(displayHost: displayHost, segments: Array(segments.dropFirst()))
        }
        if lower == "c" {
            return .mediaLink(provider: "Telegram", host: displayHost, detail: "Message", itemHint: nil)
        }
        if first.hasPrefix("+") || lower == "joinchat" {
            return .mediaLink(provider: "Telegram", host: displayHost, detail: "Invite", itemHint: nil)
        }
        if telegramReserved.contains(lower) {
            return .mediaLink(provider: "Telegram", host: displayHost, detail: nil, itemHint: nil)
        }
        let detail = segments.count >= 2 && segments[1].allSatisfy(\.isNumber) ? "Message" : "Channel"
        return .mediaLink(provider: "Telegram", host: displayHost, detail: detail, itemHint: "@\(first)")
    }

    static func parseWhatsAppLink(displayHost: String, segments: [String]) -> LinkShape {
        if displayHost == "chat.whatsapp.com" {
            return .mediaLink(provider: "WhatsApp", host: displayHost, detail: "Group", itemHint: nil)
        }
        if displayHost == "wa.me", let first = segments.first {
            let digits = first.filter(\.isNumber)
            let hint = (7...15).contains(digits.count) ? "+\(digits)" : nil
            return .mediaLink(provider: "WhatsApp", host: displayHost, detail: "Chat", itemHint: hint)
        }
        return .mediaLink(provider: "WhatsApp", host: displayHost, detail: "Chat", itemHint: nil)
    }

    static func parseFacebookLink(displayHost: String, segments: [String]) -> LinkShape {
        let firstLower = segments.first?.lowercased()
        if firstLower == "reel" || firstLower == "watch" {
            return .mediaLink(provider: "Facebook", host: displayHost, detail: "Video", itemHint: nil)
        }
        if firstLower == "groups", segments.count >= 2 {
            return .mediaLink(
                provider: "Facebook", host: displayHost, detail: "Group", itemHint: humanizeSlug(segments[1])
            )
        }
        return .mediaLink(provider: "Facebook", host: displayHost, detail: nil, itemHint: nil)
    }
}
