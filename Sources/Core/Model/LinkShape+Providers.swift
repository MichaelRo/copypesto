// SPDX-License-Identifier: MIT
import Foundation

extension LinkShape {
    static func parseGoogleOrAppleMaps(host: String, segments: [String]) -> LinkShape? {
        let isGoogleHost = host == "google.com" || hasSubdomainSuffix(host, ".google.com")
        let isGoogleMaps = (isGoogleHost && segments.first == "maps") || host == "maps.google.com"
        guard isGoogleMaps || host == "maps.apple.com" else { return nil }
        let provider = host == "maps.apple.com" ? "Apple Maps" : "Google Maps"

        if let placeIdx = segments.firstIndex(of: "place"), segments.indices.contains(placeIdx + 1) {
            let decoded = decodeMapSegment(segments[placeIdx + 1])
            if !decoded.isEmpty { return .mapPlace(provider: provider, place: decoded) }
        }
        if isGoogleMaps, let dirIdx = segments.firstIndex(of: "dir") {
            let dest = segments.dropFirst(dirIdx + 1)
                .last(where: { !$0.hasPrefix("@") && !$0.contains("=") })
                .map(decodeMapSegment)
            let label = if let dest, !dest.isEmpty {
                "Directions \u{2192} \(dest)"
            } else {
                "Directions"
            }
            return .mapPlace(provider: provider, place: label)
        }
        if isGoogleMaps, let coordSeg = segments.first(where: { $0.hasPrefix("@") }),
           let formatted = formatMapCoordinates(coordSeg)
        {
            return .mapPlace(provider: provider, place: formatted)
        }
        return nil
    }

    private static func decodeMapSegment(_ raw: String) -> String {
        let spaced = raw.replacingOccurrences(of: "+", with: " ")
        return sanitizeDisplay(spaced.removingPercentEncoding ?? spaced)
    }

    private static func formatMapCoordinates(_ segment: String) -> String? {
        let parts = segment.dropFirst().split(separator: ",")
        guard parts.count >= 2,
              let lat = Double(parts[0]), let lon = Double(parts[1]),
              lat.isFinite, lon.isFinite, (-90.0...90.0).contains(lat), (-180.0...180.0).contains(lon) else
        {
            return nil
        }
        let ns = lat >= 0 ? "N" : "S"
        let ew = lon >= 0 ? "E" : "W"
        return String(format: "%.4f\u{00B0} %@, %.4f\u{00B0} %@", abs(lat), ns, abs(lon), ew)
    }

    private static let amazonHosts: Set<String> = [
        "amazon.com", "amazon.co.uk", "amazon.de", "amazon.ca", "amazon.co.jp", "amazon.fr",
        "amazon.es", "amazon.it", "amazon.com.au", "amazon.in", "amazon.nl", "amazon.se",
        "amazon.pl", "amazon.sg", "amazon.ae", "amazon.com.br", "amazon.com.mx"
    ]
    private static let stackExchangeProviders: [String: String] = [
        "stackoverflow.com": "Stack Overflow",
        "superuser.com": "Super User",
        "serverfault.com": "Server Fault",
        "askubuntu.com": "Ask Ubuntu"
    ]
    private static let slackExcludedSubdomains: Set<String> = [
        "www", "api", "status", "help", "slack", "get", "my", "files"
    ]
    private static let wikipediaSkippedNamespaces: Set<String> = [
        "special", "user", "user_talk", "talk", "wikipedia", "file", "help", "portal", "category", "template"
    ]

    static func parseExtendedLink(host: String, segments: [String], isSlackThread: Bool = false) -> LinkShape? {
        let displayHost = stripCommonPrefix(host)
        if let tier1 = parseTier1Link(
            host: host, displayHost: displayHost, segments: segments, isSlackThread: isSlackThread
        ) {
            return tier1
        }
        return parseTier2Link(host: host, displayHost: displayHost, segments: segments)
    }

    private static func stripCommonPrefix(_ host: String) -> String {
        if host.hasPrefix("www.") { return String(host.dropFirst(4)) }
        if host.hasPrefix("m."), host.dropFirst(2).contains(".") { return String(host.dropFirst(2)) }
        return host
    }

    private static func parseTier1Link(
        host: String, displayHost: String, segments: [String], isSlackThread: Bool
    )
    -> LinkShape? {
        if displayHost == "reddit.com" || host == "old.reddit.com" {
            return parseRedditLink(displayHost: host == "old.reddit.com" ? host : displayHost, segments: segments)
        }
        if displayHost == "apps.apple.com" {
            return parseAppStoreLink(displayHost: displayHost, segments: segments)
        }
        if host == "app.slack.com" || hasSubdomainSuffix(host, ".slack.com") {
            return parseSlackLink(host: host, segments: segments, isThread: isSlackThread)
        }
        if isWikipediaHost(host) {
            return parseWikipediaLink(host: host, segments: segments)
        }
        if amazonHosts.contains(displayHost) {
            return parseAmazonLink(displayHost: displayHost, segments: segments)
        }
        if let provider = stackExchangeProviders[displayHost] {
            return parseStackExchangeLink(provider: provider, displayHost: displayHost, segments: segments)
        }
        if displayHost == "discord.com" || displayHost == "discord.gg" || displayHost == "discordapp.com" {
            return parseDiscordLink(displayHost: displayHost, segments: segments)
        }
        return nil
    }

    private static func parseTier2Link(host: String, displayHost: String, segments: [String]) -> LinkShape? {
        if let ai = parseAIChatLink(displayHost: displayHost, segments: segments) {
            return ai
        }
        if displayHost == "drive.google.com" {
            return parseGoogleDriveLink(segments: segments)
        }
        if displayHost == "dropbox.com" {
            return parseDropboxLink(segments: segments)
        }
        if displayHost == "messenger.com" || displayHost == "m.me" {
            return parseMessengerLink(displayHost: displayHost, segments: segments)
        }
        if let pkg = parsePackageRegistryLink(displayHost: displayHost, segments: segments) {
            return pkg
        }
        if displayHost == "podcasts.apple.com" {
            return parseApplePodcastsLink(displayHost: displayHost, segments: segments)
        }
        if displayHost == "threads.net" || displayHost == "threads.com" {
            return parseThreadsLink(displayHost: displayHost, segments: segments)
        }
        if displayHost == "bsky.app" {
            return parseBlueskyLink(displayHost: displayHost, segments: segments)
        }
        if hasSubdomainSuffix(host, ".substack.com") || displayHost == "medium.com" {
            return parsePublishingLink(host: host, displayHost: displayHost, segments: segments)
        }
        if displayHost == "publish.obsidian.md" {
            return parseObsidianPublishLink(segments: segments)
        }
        return nil
    }

    private static func parseRedditLink(displayHost: String, segments: [String]) -> LinkShape? {
        guard let first = segments.first?.lowercased() else {
            return .mediaLink(provider: "Reddit", host: displayHost, detail: nil, itemHint: nil)
        }
        if first == "r", segments.count >= 2 {
            let sub = "r/\(segments[1])"
            if segments.count >= 3, segments[2].lowercased() == "s" {
                return .mediaLink(provider: "Reddit", host: displayHost, detail: sub, itemHint: nil)
            }
            if segments.count >= 5, segments[2].lowercased() == "comments" {
                return .mediaLink(
                    provider: "Reddit",
                    host: displayHost,
                    detail: sub,
                    itemHint: humanizeSlug(segments[4])
                )
            }
            return .mediaLink(provider: "Reddit", host: displayHost, detail: sub, itemHint: nil)
        }
        if first == "u" || first == "user", segments.count >= 2 {
            return .mediaLink(provider: "Reddit", host: displayHost, detail: "Profile", itemHint: "u/\(segments[1])")
        }
        if first == "s" { return nil }
        return .mediaLink(provider: "Reddit", host: displayHost, detail: nil, itemHint: nil)
    }

    private static func parseAppStoreLink(displayHost: String, segments: [String]) -> LinkShape {
        let rest = dropStorefrontPrefix(segments)
        guard let kind = rest.first?.lowercased() else {
            return .mediaLink(provider: "App Store", host: displayHost, detail: nil, itemHint: nil)
        }
        switch kind {
        case "app":
            let slug = (rest.count >= 2 && !isNumericAppStoreID(rest[1])) ? humanizeSlug(rest[1]) : nil
            return .mediaLink(provider: "App Store", host: displayHost, detail: "App", itemHint: slug)
        case "developer":
            let slug = (rest.count >= 2 && !isNumericAppStoreID(rest[1])) ? humanizeSlug(rest[1]) : nil
            return .mediaLink(provider: "App Store", host: displayHost, detail: "Developer", itemHint: slug)
        case "story":
            return .mediaLink(provider: "App Store", host: displayHost, detail: "Story", itemHint: nil)
        default:
            return .mediaLink(provider: "App Store", host: displayHost, detail: nil, itemHint: nil)
        }
    }

    private static func parseApplePodcastsLink(displayHost: String, segments: [String]) -> LinkShape {
        let rest = dropStorefrontPrefix(segments)
        let isPodcast = rest.first?.lowercased() == "podcast"
        let slug = (isPodcast && rest.count >= 2 && !isNumericAppStoreID(rest[1])) ? humanizeSlug(rest[1]) : nil
        return .mediaLink(
            provider: "Apple Podcasts",
            host: displayHost,
            detail: isPodcast ? "Podcast" : nil,
            itemHint: slug
        )
    }

    private static func dropStorefrontPrefix(_ segments: [String]) -> [String] {
        guard let first = segments.first, first.count == 2, first.allSatisfy(\.isLetter) else { return segments }
        return Array(segments.dropFirst())
    }

    private static func isNumericAppStoreID(_ segment: String) -> Bool {
        segment.lowercased().hasPrefix("id") && segment.count > 2 && segment.dropFirst(2).allSatisfy(\.isNumber)
    }

    private static let minSlackTimestamp: TimeInterval = 1_356_998_400 // 2013-01-01T00:00:00Z
    private static let maxSlackTimestamp: TimeInterval = 4_102_444_800 // 2100-01-01T00:00:00Z

    private static func parseSlackLink(host: String, segments: [String], isThread: Bool) -> LinkShape? {
        let first = segments.first?.lowercased()
        if host == "app.slack.com" {
            let detail: String? = switch first {
            case "huddle": "Huddle"
            case "client": "Channel"
            default: nil
            }
            return .slackLink(workspace: host, channelID: nil, detail: detail, messageTimestamp: nil)
        }
        var workspace = String(host.dropLast(".slack.com".count))
        if workspace.hasSuffix(".enterprise") {
            workspace = String(workspace.dropLast(".enterprise".count))
        }
        guard !workspace.isEmpty, !workspace.contains("."), !slackExcludedSubdomains.contains(workspace) else {
            return nil
        }
        switch first {
        case "archives":
            let channelID = segments.count >= 2 ? validatedSlackChannelID(segments[1]) : nil
            let timestamp = segments.count >= 3 ? parseSlackMessageTimestamp(segments[2]) : nil
            let detail = slackArchiveDetail(channelID: channelID, hasTimestamp: timestamp != nil, isThread: isThread)
            return .slackLink(
                workspace: workspace, channelID: channelID, detail: detail, messageTimestamp: timestamp
            )
        case "huddle":
            return .slackLink(workspace: workspace, channelID: nil, detail: "Huddle", messageTimestamp: nil)
        case "join", "t":
            return .slackLink(workspace: workspace, channelID: nil, detail: "Invite", messageTimestamp: nil)
        case "messages":
            return .slackLink(workspace: workspace, channelID: nil, detail: "DM", messageTimestamp: nil)
        default:
            return .slackLink(workspace: workspace, channelID: nil, detail: nil, messageTimestamp: nil)
        }
    }

    private static func slackArchiveDetail(channelID: String?, hasTimestamp: Bool, isThread: Bool) -> String {
        if hasTimestamp { return isThread ? "Thread" : "Message" }
        switch channelID?.first {
        case "D": return "DM"
        case "G": return "Private"
        default: return "Channel"
        }
    }

    private static func validatedSlackChannelID(_ raw: String) -> String? {
        let upper = raw.uppercased()
        guard (9...15).contains(upper.count),
              let lead = upper.first, lead == "C" || lead == "G" || lead == "D",
              upper.allSatisfy({ $0.isASCII && ($0.isUppercase || $0.isNumber) }) else { return nil }
        return upper
    }

    private static func parseSlackMessageTimestamp(_ raw: String) -> TimeInterval? {
        guard raw.count == 17, raw.first == "p" || raw.first == "P" else { return nil }
        let digits = raw.dropFirst()
        guard digits.allSatisfy({ $0.isASCII && $0.isNumber }),
              let seconds = TimeInterval(digits.prefix(10)),
              seconds >= minSlackTimestamp, seconds <= maxSlackTimestamp else { return nil }
        return seconds
    }

    private static func isWikipediaHost(_ host: String) -> Bool {
        guard host.hasSuffix(".wikipedia.org") else { return false }
        let prefix = host.dropLast(".wikipedia.org".count)
        let parts = prefix.split(separator: ".", omittingEmptySubsequences: false)
        guard let lang = parts.first, (2...3).contains(lang.count),
              lang.allSatisfy({ $0.isASCII && $0.isLetter }) else { return false }
        return parts.count == 1 || (parts.count == 2 && parts[1] == "m")
    }

    private static func parseWikipediaLink(host: String, segments: [String]) -> LinkShape? {
        guard segments.count >= 2, segments[0].lowercased() == "wiki" else { return nil }
        let decodedRaw = segments[1].removingPercentEncoding ?? segments[1]
        if let colon = decodedRaw.firstIndex(of: ":") {
            let ns = decodedRaw[..<colon].replacingOccurrences(of: " ", with: "_").lowercased()
            if wikipediaSkippedNamespaces.contains(ns) { return nil }
        }
        let title = sanitizeDisplay(decodedRaw.replacingOccurrences(of: "_", with: " "))
        guard !title.isEmpty else { return nil }
        return .workspaceDoc(provider: "Wikipedia", title: title, breadcrumb: host)
    }

    private static func parseAmazonLink(displayHost: String, segments: [String]) -> LinkShape? {
        if let dpIdx = segments.firstIndex(where: { $0.lowercased() == "dp" }),
           segments.indices.contains(dpIdx + 1), isASIN(segments[dpIdx + 1])
        {
            let title: String?
            if dpIdx > 0 {
                let before = segments[dpIdx - 1]
                let lowerBefore = before.lowercased()
                title = (lowerBefore == "gp" || lowerBefore == "product") ? nil : humanizeSlug(before)
            } else {
                title = nil
            }
            return .mediaLink(provider: "Amazon", host: displayHost, detail: "Product", itemHint: title)
        }
        if segments.count >= 3, segments[0].lowercased() == "gp", segments[1].lowercased() == "product",
           isASIN(segments[2])
        {
            return .mediaLink(provider: "Amazon", host: displayHost, detail: "Product", itemHint: nil)
        }
        return nil
    }

    private static func isASIN(_ segment: String) -> Bool {
        segment.count == 10 && segment.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) }
    }

    private static func parseStackExchangeLink(
        provider: String,
        displayHost: String,
        segments: [String]
    )
    -> LinkShape? {
        guard let first = segments.first?.lowercased() else { return nil }
        if first == "questions", segments.count >= 3, segments[1].allSatisfy(\.isNumber) {
            return .workspaceDoc(provider: provider, title: humanizeSlug(segments[2]), breadcrumb: displayHost)
        }
        if first == "q" || first == "a", segments.count >= 2, segments[1].allSatisfy(\.isNumber) {
            return .workspaceDoc(provider: provider, title: nil, breadcrumb: displayHost)
        }
        return nil
    }

    private static func parseDiscordLink(displayHost: String, segments: [String]) -> LinkShape {
        if displayHost == "discord.gg" || segments.first?.lowercased() == "invite" {
            return .mediaLink(provider: "Discord", host: displayHost, detail: "Invite", itemHint: nil)
        }
        if segments.first?.lowercased() == "channels" {
            if segments.count >= 2, segments[1] == "@me" {
                return .mediaLink(provider: "Discord", host: displayHost, detail: "DM", itemHint: nil)
            }
            let detail = segments.count >= 4 ? "Message" : "Channel"
            return .mediaLink(provider: "Discord", host: displayHost, detail: detail, itemHint: nil)
        }
        return .mediaLink(provider: "Discord", host: displayHost, detail: nil, itemHint: nil)
    }

    private static let aiChatProviders: [String: (name: String, kinds: [String: String])] = [
        "claude.ai": (
            "Claude",
            ["share": "Shared Chat", "artifacts": "Artifact", "project": "Project", "chat": "Chat"]
        ),
        "chatgpt.com": ("ChatGPT", ["share": "Shared Chat", "g": "GPT", "c": "Chat"]),
        "chat.openai.com": ("ChatGPT", ["share": "Shared Chat", "g": "GPT", "c": "Chat"]),
        "gemini.google.com": ("Gemini", ["share": "Shared Chat", "gem": "Gem", "app": "Chat"])
    ]

    private static func parseAIChatLink(displayHost: String, segments: [String]) -> LinkShape? {
        let first = segments.first?.lowercased()
        if let entry = aiChatProviders[displayHost] {
            let kind = first.flatMap { entry.kinds[$0] }
            return .workspaceDoc(provider: entry.name, title: nil, breadcrumb: kind)
        }
        if displayHost == "perplexity.ai" {
            if first == "search", segments.count >= 2 {
                return .workspaceDoc(
                    provider: "Perplexity",
                    title: stripTrailingTokenSlug(segments[1]),
                    breadcrumb: "Search"
                )
            }
            return .workspaceDoc(provider: "Perplexity", title: nil, breadcrumb: nil)
        }
        return nil
    }

    private static func stripTrailingTokenSlug(_ segment: String) -> String? {
        let parts = segment.split(separator: "-")
        guard parts.count >= 2 else {
            return looksOpaqueID(segment) ? nil : humanizeSlug(segment)
        }
        if let last = parts.last, last.count >= 12,
           last.contains(where: { $0.isNumber || $0.isUppercase || $0 == "." || $0 == "_" })
        {
            let stem = parts.dropLast().joined(separator: "-")
            return stem.isEmpty ? nil : humanizeSlug(stem)
        }
        return humanizeSlug(segment)
    }

    private static func parseGoogleDriveLink(segments: [String]) -> LinkShape {
        let lower = segments.map { $0.lowercased() }
        if lower.contains("folders") {
            return .workspaceDoc(provider: "Google Drive", title: nil, breadcrumb: "Folder")
        }
        if lower.first == "file" || lower.contains("d") {
            return .workspaceDoc(provider: "Google Drive", title: nil, breadcrumb: "File")
        }
        return .workspaceDoc(provider: "Google Drive", title: nil, breadcrumb: nil)
    }

    private static func parseDropboxLink(segments: [String]) -> LinkShape {
        let first = segments.first?.lowercased()
        let second = segments.count >= 2 ? segments[1].lowercased() : nil
        if (first == "scl" && second == "fo") || first == "sh" {
            return .workspaceDoc(provider: "Dropbox", title: nil, breadcrumb: "Folder")
        }
        if (first == "scl" && second == "fi") || first == "s" {
            let hasFileSegment = (first == "scl" && segments.count >= 4) || (first == "s" && segments.count >= 3)
            let filename = hasFileSegment ? segments.last.flatMap { seg -> String? in
                guard seg.contains("."), !looksOpaqueID(seg) else { return nil }
                let clean = sanitizeDisplay(seg.removingPercentEncoding ?? seg)
                return clean.isEmpty ? nil : clean
            } : nil
            return .workspaceDoc(provider: "Dropbox", title: filename, breadcrumb: "File")
        }
        return .workspaceDoc(provider: "Dropbox", title: nil, breadcrumb: nil)
    }

    private static func parseMessengerLink(displayHost: String, segments: [String]) -> LinkShape {
        if displayHost == "m.me", let first = segments.first {
            if first.lowercased() == "j" {
                return .mediaLink(provider: "Messenger", host: displayHost, detail: "Group", itemHint: nil)
            }
            if !first.allSatisfy(\.isNumber) {
                return .mediaLink(provider: "Messenger", host: displayHost, detail: "Chat", itemHint: "@\(first)")
            }
        }
        return .mediaLink(provider: "Messenger", host: displayHost, detail: "Chat", itemHint: nil)
    }

    private static func parsePackageRegistryLink(displayHost: String, segments: [String]) -> LinkShape? {
        let first = segments.first?.lowercased()
        switch displayHost {
        case "npmjs.com" where first == "package" && segments.count >= 2:
            let pkg = (segments[1].hasPrefix("@") && segments.count >= 3)
                ? "\(segments[1])/\(segments[2])"
                : segments[1]
            return .workspaceDoc(provider: "npm", title: sanitizeDisplay(pkg), breadcrumb: "Package")
        case "pypi.org" where first == "project" && segments.count >= 2:
            return .workspaceDoc(provider: "PyPI", title: sanitizeDisplay(segments[1]), breadcrumb: "Package")
        case "crates.io" where first == "crates" && segments.count >= 2:
            return .workspaceDoc(provider: "crates.io", title: sanitizeDisplay(segments[1]), breadcrumb: "Crate")
        case "swiftpackageindex.com" where segments.count >= 2:
            let reserved: Set = ["search", "add-a-package", "faq", "privacy", "try-in-a-playground"]
            guard !reserved.contains(first ?? "") else { return nil }
            return .repository(host: displayHost, owner: segments[0], repo: segments[1], detail: nil)
        default:
            return nil
        }
    }

    private static func parseThreadsLink(displayHost: String, segments: [String]) -> LinkShape {
        guard let first = segments.first, first.hasPrefix("@"), first.count >= 2 else {
            return .mediaLink(provider: "Threads", host: displayHost, detail: nil, itemHint: nil)
        }
        let detail = segments.count >= 2 && segments[1].lowercased() == "post" ? "Post" : "Profile"
        return .mediaLink(provider: "Threads", host: displayHost, detail: detail, itemHint: first)
    }

    private static func parseBlueskyLink(displayHost: String, segments: [String]) -> LinkShape {
        guard segments.count >= 2, segments[0].lowercased() == "profile" else {
            return .mediaLink(provider: "Bluesky", host: displayHost, detail: nil, itemHint: nil)
        }
        let handle = segments[1]
        let hint = handle.lowercased().hasPrefix("did:") ? nil : "@\(handle)"
        let detail = segments.count >= 3 && segments[2].lowercased() == "post" ? "Post" : "Profile"
        return .mediaLink(provider: "Bluesky", host: displayHost, detail: detail, itemHint: hint)
    }

    private static func parsePublishingLink(host: String, displayHost: String, segments: [String]) -> LinkShape? {
        if hasSubdomainSuffix(host, ".substack.com") {
            let sub = String(host.dropLast(".substack.com".count))
            guard !sub.isEmpty, sub != "www", !sub.contains("."),
                  segments.count >= 2, segments[0].lowercased() == "p" else { return nil }
            return .workspaceDoc(provider: "Substack", title: humanizeSlug(segments[1]), breadcrumb: sub)
        }
        if displayHost == "medium.com", segments.count >= 2 {
            let firstLower = segments[0].lowercased()
            if firstLower == "p" {
                return .workspaceDoc(provider: "Medium", title: nil, breadcrumb: "Article")
            }
            let reserved: Set = ["tag", "search", "plans", "about", "m", "me", "membership", "topics"]
            guard !reserved.contains(firstLower) else { return nil }
            let profileTabs: Set = ["about", "followers", "following", "lists"]
            if segments.count == 2, segments[0].hasPrefix("@"), profileTabs.contains(segments[1].lowercased()) {
                return nil
            }
            let slug = stripMediumHexSuffix(segments[segments.count - 1])
            guard let title = slug else { return nil }
            return .workspaceDoc(provider: "Medium", title: title, breadcrumb: segments[0])
        }
        return nil
    }

    private static func stripMediumHexSuffix(_ segment: String) -> String? {
        let parts = segment.split(separator: "-")
        guard parts.count >= 2, let last = parts.last, (8...16).contains(last.count),
              last.allSatisfy(\.isHexDigit) else
        {
            return humanizeSlug(segment)
        }
        let stem = parts.dropLast().joined(separator: "-")
        return stem.isEmpty ? nil : humanizeSlug(stem)
    }

    private static func parseObsidianPublishLink(segments: [String]) -> LinkShape? {
        guard segments.count >= 2 else { return nil }
        let raw = segments.last ?? ""
        let decoded = (raw.removingPercentEncoding ?? raw).replacingOccurrences(of: "+", with: " ")
        let title = sanitizeDisplay(decoded)
        guard !title.isEmpty else { return nil }
        return .workspaceDoc(provider: "Obsidian", title: title, breadcrumb: segments[0])
    }
}
