// SPDX-License-Identifier: MIT
import Foundation

/// One autocomplete suggestion offered when the person types `@` in the search field.
public struct SearchTokenHint: Sendable, Equatable, Identifiable {
    public let token: String
    public let label: String
    public let symbolName: String
    public let appendsSpace: Bool

    public var id: String {
        token
    }

    public init(token: String, label: String, symbolName: String, appendsSpace: Bool = true) {
        self.token = token
        self.label = label
        self.symbolName = symbolName
        self.appendsSpace = appendsSpace
    }
}

/// Structured filters and free-text terms parsed from a search field query (e.g. `@sensitive api`, `@code @today func`,
/// `from:safari`). Pure value type, zero regex, O(tokens).
public struct ParsedSearchQuery: Sendable, Equatable {
    public var text: String
    public var types: Set<ClipboardType>
    public var dateFilter: SearchDateFilter
    public var sensitiveOnly: Bool
    public var nsfwOnly: Bool
    public var pinnedOnly: Bool
    public var snippetsOnly: Bool
    public var remoteOnly: Bool
    public var anyMark: Bool
    public var marks: Set<ClipMark>
    public var appFilters: [String]
    public var tagPrefixes: [String]

    public init(
        text: String = "",
        types: Set<ClipboardType> = [],
        dateFilter: SearchDateFilter = .all,
        sensitiveOnly: Bool = false,
        nsfwOnly: Bool = false,
        pinnedOnly: Bool = false,
        snippetsOnly: Bool = false,
        remoteOnly: Bool = false,
        anyMark: Bool = false,
        marks: Set<ClipMark> = [],
        appFilters: [String] = [],
        tagPrefixes: [String] = []
    ) {
        self.text = text
        self.types = types
        self.dateFilter = dateFilter
        self.sensitiveOnly = sensitiveOnly
        self.nsfwOnly = nsfwOnly
        self.pinnedOnly = pinnedOnly
        self.snippetsOnly = snippetsOnly
        self.remoteOnly = remoteOnly
        self.anyMark = anyMark
        self.marks = marks
        self.appFilters = appFilters
        self.tagPrefixes = tagPrefixes
    }

    public var hasStructuredFilters: Bool {
        !types.isEmpty || dateFilter != .all || sensitiveOnly || nsfwOnly || pinnedOnly || snippetsOnly
            || remoteOnly || anyMark || !marks.isEmpty || !appFilters.isEmpty || !tagPrefixes.isEmpty
    }

    public var isEmpty: Bool {
        text.isEmpty && !hasStructuredFilters
    }
}

/// Parses keyboard-only `@` filter tokens and `from:` app filters alongside free-text search terms.
public enum SearchTokenParser {
    private static let typeTokens: [String: ClipboardType] = [
        "text": .text,
        "link": .url, "links": .url, "url": .url, "urls": .url,
        "image": .image, "images": .image, "img": .image, "photo": .image, "photos": .image,
        "screenshot": .image, "screenshots": .image,
        "code": .code,
        "file": .file, "files": .file,
        "color": .color, "colors": .color, "colour": .color, "colours": .color
    ]

    private static let dateTokens: [String: SearchDateFilter] = [
        "today": .today,
        "yesterday": .yesterday,
        "week": .week,
        "month": .month
    ]

    private static let markTokens: [String: ClipMark] = Dictionary(
        uniqueKeysWithValues: ClipMark.allCases.map { ($0.rawValue, $0) }
    )

    public static let builtInHints: [SearchTokenHint] = [
        SearchTokenHint(token: "@sensitive", label: String(localized: "Sensitive & secrets"), symbolName: "eye.slash"),
        SearchTokenHint(token: "@pinned", label: String(localized: "Pinned"), symbolName: "pin"),
        SearchTokenHint(token: "@snippets", label: String(localized: "Snippets"), symbolName: "text.badge.plus"),
        SearchTokenHint(token: "@today", label: String(localized: "Today"), symbolName: "calendar"),
        SearchTokenHint(token: "@yesterday", label: String(localized: "Yesterday"), symbolName: "calendar"),
        SearchTokenHint(token: "@week", label: String(localized: "Last 7 days"), symbolName: "calendar"),
        SearchTokenHint(token: "@month", label: String(localized: "Last 30 days"), symbolName: "calendar"),
        SearchTokenHint(token: "@link", label: String(localized: "Links"), symbolName: "link"),
        SearchTokenHint(token: "@image", label: String(localized: "Images"), symbolName: "photo"),
        SearchTokenHint(
            token: "@code",
            label: String(localized: "Code"),
            symbolName: "chevron.left.forwardslash.chevron.right"
        ),
        SearchTokenHint(token: "@file", label: String(localized: "Files"), symbolName: "doc"),
        SearchTokenHint(token: "@color", label: String(localized: "Colors"), symbolName: "paintpalette"),
        SearchTokenHint(token: "@text", label: String(localized: "Text"), symbolName: "doc.text"),
        SearchTokenHint(
            token: "@remote",
            label: String(localized: "Other devices"),
            symbolName: "laptopcomputer.and.iphone"
        ),
        SearchTokenHint(token: "@marked", label: String(localized: "Any color mark"), symbolName: "tag"),
        SearchTokenHint(
            token: "@app:",
            label: String(localized: "From app…"),
            symbolName: "app.badge",
            appendsSpace: false
        )
    ]

    /// Parses `raw` into structured tokens and remaining plain text. Plain queries with no `@` or `from:` prefix keep
    /// their exact trimmed text verbatim.
    public static func parse(_ raw: String) -> ParsedSearchQuery {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return ParsedSearchQuery() }

        let parts = trimmed.split(whereSeparator: \.isWhitespace).map(String.init)
        let hasCandidate = parts.contains { part in
            part.hasPrefix("@") || part.lowercased().hasPrefix("from:")
        }
        guard hasCandidate else {
            return ParsedSearchQuery(text: trimmed)
        }

        let maxTokens = 32
        var result = ParsedSearchQuery()
        var textParts: [String] = []
        var consumedCount = 0
        for part in parts {
            if consumedCount < maxTokens, consumeToken(part, into: &result) {
                consumedCount += 1
            } else {
                textParts.append(part)
            }
        }
        result.text = textParts.joined(separator: " ")
        return result
    }

    private static func consumeToken(_ part: String, into result: inout ParsedSearchQuery) -> Bool {
        let lower = part.lowercased()
        if lower.hasPrefix("from:") {
            let app = String(lower.dropFirst(5)).trimmingCharacters(in: .punctuationCharacters)
            guard !app.isEmpty else { return false }
            if !result.appFilters.contains(app) { result.appFilters.append(app) }
            return true
        }
        guard part.hasPrefix("@") else { return false }
        let body = String(lower.dropFirst())
        guard !body.isEmpty else { return false }
        if body.hasPrefix("app:") {
            let app = String(body.dropFirst(4)).trimmingCharacters(in: .punctuationCharacters)
            guard !app.isEmpty else { return false }
            if !result.appFilters.contains(app) { result.appFilters.append(app) }
            return true
        }
        if consumeBuiltInAtToken(body, into: &result) {
            return true
        }
        if !result.tagPrefixes.contains(body) { result.tagPrefixes.append(body) }
        return true
    }

    private static func consumeBuiltInAtToken(_ body: String, into result: inout ParsedSearchQuery) -> Bool {
        switch body {
        case "sensitive", "secret", "secrets":
            result.sensitiveOnly = true
            return true
        case "nsfw":
            result.nsfwOnly = true
            return true
        case "pinned", "pin":
            result.pinnedOnly = true
            return true
        case "snippet", "snippets":
            result.snippetsOnly = true
            return true
        case "remote", "other", "synced":
            result.remoteOnly = true
            return true
        case "marked", "mark":
            result.anyMark = true
            return true
        default:
            break
        }
        if let type = typeTokens[body] {
            result.types.insert(type)
            return true
        }
        if let date = dateTokens[body] {
            result.dateFilter = date
            return true
        }
        if let mark = markTokens[body] {
            result.marks.insert(mark)
            return true
        }
        return false
    }

    /// Returns matching `@` token hints when the user is currently typing an `@` token at the end of `rawQuery`.
    /// Returns empty once a space follows the token or when the trailing token is already an exact built-in match.
    public static func autocompleteHints(
        for rawQuery: String,
        userTags: [String] = [],
        limit: Int = 8
    )
    -> [SearchTokenHint] {
        guard !rawQuery.isEmpty, !(rawQuery.last?.isWhitespace ?? true) else { return [] }
        let trailing = rawQuery.split(whereSeparator: \.isWhitespace).last.map(String.init) ?? ""
        guard trailing.hasPrefix("@") else { return [] }
        let typed = trailing.lowercased()
        let prefix = String(typed.dropFirst())
        if prefix.hasPrefix("app:") { return [] }

        var allHints = builtInHints
        for mark in ClipMark.allCases {
            if let name = mark.name {
                allHints.append(SearchTokenHint(token: "@\(mark.rawValue)", label: name, symbolName: "circle.fill"))
            }
        }
        var seenTokens = Set(allHints.map(\.token))
        for tag in userTags {
            let token = "@\(tag.lowercased())"
            guard seenTokens.insert(token).inserted else { continue }
            allHints.append(SearchTokenHint(token: "@\(tag)", label: tag, symbolName: "number"))
        }

        // Hide the popup once the user has finished typing an exact token with no longer completions.
        let matching = allHints.filter { hint in
            prefix.isEmpty || hint.token.lowercased().hasPrefix(typed)
        }
        if matching.count == 1, matching[0].token.lowercased() == typed {
            return []
        }
        return Array(matching.prefix(limit))
    }

    /// Replaces the trailing `@...` fragment in `rawQuery` with `hint.token` (plus a trailing space when appropriate).
    public static func applying(_ hint: SearchTokenHint, to rawQuery: String) -> String {
        let suffix = hint.appendsSpace ? "\(hint.token) " : hint.token
        guard let range = rawQuery.range(of: "@", options: .backwards) else {
            return rawQuery.isEmpty ? suffix : "\(rawQuery) \(suffix)"
        }
        let beforeAt = rawQuery[..<range.lowerBound]
        return "\(beforeAt)\(suffix)"
    }
}
