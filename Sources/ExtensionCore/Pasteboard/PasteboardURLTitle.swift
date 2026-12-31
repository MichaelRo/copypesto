// SPDX-License-Identifier: MIT
import Foundation

/// Zero-network extraction of a human-readable link title already present on the pasteboard (`public.url-name`,
/// `WebURLsWithTitlePboardType`, or a matching `<a href="...">Title</a>` in `public.html`). Gives GHE/VPN and
/// authenticated links their real title at copy time without touching the network or relaxing SSRF rules (ADR 0005).
public enum PasteboardURLTitle {
    public static let maxTitleBytes = 4 * 1024
    public static let maxWebURLsPlistBytes = 16 * 1024
    private static let maxTitleCharacters = 200
    private static let maxCandidateURLCharacters = 4096

    private static let rejectedGenericTitles: Set<String> = [
        "sign in", "sign in to github", "log in", "login", "sso", "single sign-on",
        "access denied", "unauthorized", "forbidden", "404", "not found", "page not found"
    ]

    public static func extract(
        urlString: String,
        urlName: String?,
        webURLsWithTitle: Data?,
        htmlData: Data?
    )
    -> String? {
        guard !hasEmbeddedCredentials(urlString) else { return nil }
        if let urlName, let clean = sanitize(urlName, forURL: urlString) {
            return clean
        }
        if let webURLsWithTitle, let fromPlist = titleFromWebURLsPlist(webURLsWithTitle, matching: urlString),
           let clean = sanitize(fromPlist, forURL: urlString)
        {
            return clean
        }
        if let htmlData, let fromHTML = titleFromHTMLAnchor(htmlData, matching: urlString) {
            return fromHTML
        }
        return nil
    }

    private static func hasEmbeddedCredentials(_ rawURL: String) -> Bool {
        let trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let components = URLComponents(string: trimmed) else { return false }
        return components.user != nil || components.password != nil
    }

    public static func sanitize(_ raw: String, forURL urlString: String) -> String? {
        var scalars = String.UnicodeScalarView()
        scalars.reserveCapacity(min(raw.unicodeScalars.count, maxTitleCharacters))
        var pendingSpace = false
        for scalar in raw.unicodeScalars {
            let category = scalar.properties.generalCategory
            if category == .control || category == .format || category == .privateUse || category == .surrogate {
                if scalar == "\t" || scalar == "\n" || scalar == "\r", !scalars.isEmpty {
                    pendingSpace = true
                }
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
            if scalars.count >= maxTitleCharacters { break }
        }
        let cleaned = String(scalars).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }
        let lower = cleaned.lowercased()
        if rejectedGenericTitles.contains(lower) { return nil }
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") { return nil }
        if looksLikeCredentialOrURLAuthority(cleaned) { return nil }
        if isTrivialEcho(cleaned, of: urlString) { return nil }
        return cleaned
    }

    private static func looksLikeCredentialOrURLAuthority(_ candidate: String) -> Bool {
        if let comps = URLComponents(string: candidate), comps.user != nil || comps.password != nil {
            return true
        }
        guard !candidate.contains(" "), let atIndex = candidate.firstIndex(of: "@") else { return false }
        let beforeAt = candidate[..<atIndex]
        let afterAt = candidate[candidate.index(after: atIndex)...]
        guard !beforeAt.isEmpty, !beforeAt.contains("/") else { return false }
        let authorityHost = afterAt.prefix(while: { $0 != "/" && $0 != "?" && $0 != "#" })
        return !authorityHost.isEmpty && (beforeAt.contains(":") || authorityHost.contains("."))
    }

    private static func isTrivialEcho(_ candidate: String, of urlString: String) -> Bool {
        let normalizedCandidate = stripTrailingSlash(
            candidate.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        )
        let normalizedURL = stripTrailingSlash(
            urlString.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        )
        if normalizedCandidate == normalizedURL { return true }
        let schemeless = normalizedURL
            .replacingOccurrences(of: "https://", with: "")
            .replacingOccurrences(of: "http://", with: "")
        if normalizedCandidate == schemeless { return true }
        if let components = URLComponents(string: urlString) {
            let host = components.host?.lowercased() ?? ""
            if !host.isEmpty {
                if normalizedCandidate == host { return true }
                let hostAndPath = stripTrailingSlash(host + components.path.lowercased())
                if normalizedCandidate == hostAndPath { return true }
            }
        }
        return false
    }

    private static func stripTrailingSlash(_ value: String) -> String {
        value.hasSuffix("/") ? String(value.dropLast()) : value
    }

    private static func normalizedComparisonURL(_ raw: String) -> String {
        stripTrailingSlash(raw.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private static func titleFromWebURLsPlist(_ data: Data, matching urlString: String) -> String? {
        guard data.count <= maxWebURLsPlistBytes,
              let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let arrays = plist as? [[String]],
              arrays.count >= 2 else { return nil }
        let urls = arrays[0]
        let titles = arrays[1]
        let target = normalizedComparisonURL(urlString)
        for (index, candidate) in urls.enumerated() where index < titles.count {
            if normalizedComparisonURL(candidate) == target {
                return titles[index]
            }
        }
        return nil
    }

    private static func titleFromHTMLAnchor(_ data: Data, matching urlString: String) -> String? {
        guard !data.isEmpty else { return nil }
        // Lossy UTF-8 decoding keeps valid content intact even if the 64 KB prefix splits a multi-byte scalar.
        // swiftlint:disable:next optional_data_string_conversion
        let html = String(decoding: data.prefix(64 * 1024), as: UTF8.self)
        let target = normalizedComparisonURL(urlString)
        var searchStart = html.startIndex
        while let openRange = html.range(
            of: "<a", options: [.caseInsensitive, .literal], range: searchStart..<html.endIndex
        ) {
            let afterTag = openRange.upperBound
            guard afterTag < html.endIndex else { break }
            let nextChar = html[afterTag]
            guard nextChar == " " || nextChar == "\t" || nextChar == "\n" || nextChar == "\r" else {
                searchStart = afterTag
                continue
            }
            guard let closeOpen = findTagClose(in: html, from: afterTag),
                  let closeAnchor = html.range(
                      of: "</a>", options: [.caseInsensitive, .literal],
                      range: html.index(after: closeOpen)..<html.endIndex
                  ) else
            {
                break
            }
            let attrs = String(html[afterTag..<closeOpen])
            if let href = extractHref(from: attrs),
               normalizedComparisonURL(decodeBasicEntities(href)) == target
            {
                let inner = String(html[html.index(after: closeOpen)..<closeAnchor.lowerBound])
                let decoded = decodeBasicEntities(stripNonContentAndTags(inner))
                if let clean = sanitize(decoded, forURL: urlString) {
                    return clean
                }
            }
            searchStart = closeAnchor.upperBound
        }
        return nil
    }

    /// Finds the closing `>` of an opening HTML tag while respecting quoted attribute values.
    private static func findTagClose(in html: String, from start: String.Index) -> String.Index? {
        var idx = start
        var activeQuote: Character?
        while idx < html.endIndex {
            let ch = html[idx]
            if let quote = activeQuote {
                if ch == quote { activeQuote = nil }
            } else if ch == "\"" || ch == "'" {
                activeQuote = ch
            } else if ch == ">" {
                return idx
            }
            idx = html.index(after: idx)
        }
        return nil
    }

    /// Sequential HTML attribute tokenizer: skips quoted attribute values as opaque so `title="href='...'"` cannot
    /// spoof a real `href` attribute.
    private static func extractHref(from attributes: String) -> String? {
        var idx = attributes.startIndex
        while idx < attributes.endIndex {
            while idx < attributes.endIndex, attributes[idx].isWhitespace || attributes[idx] == "/" {
                idx = attributes.index(after: idx)
            }
            guard idx < attributes.endIndex else { return nil }
            let nameStart = idx
            while idx < attributes.endIndex, !attributes[idx].isWhitespace, attributes[idx] != "=",
                  attributes[idx] != "/"
            {
                idx = attributes.index(after: idx)
            }
            let name = attributes[nameStart..<idx].lowercased()
            while idx < attributes.endIndex, attributes[idx].isWhitespace {
                idx = attributes.index(after: idx)
            }
            guard idx < attributes.endIndex, attributes[idx] == "=" else {
                continue
            }
            idx = attributes.index(after: idx)
            while idx < attributes.endIndex, attributes[idx].isWhitespace {
                idx = attributes.index(after: idx)
            }
            guard idx < attributes.endIndex else { return nil }
            let value: String
            let ch = attributes[idx]
            if ch == "\"" || ch == "'" {
                let start = attributes.index(after: idx)
                guard let end = attributes[start...].firstIndex(of: ch) else { return nil }
                value = String(attributes[start..<end])
                idx = attributes.index(after: end)
            } else {
                let end = attributes[idx...].firstIndex(where: \.isWhitespace) ?? attributes.endIndex
                value = String(attributes[idx..<end])
                idx = end
            }
            if name == "href" {
                return value
            }
        }
        return nil
    }

    private static func stripNonContentAndTags(_ html: String) -> String {
        var cleaned = html
        for tag in ["script", "style"] {
            while let open = cleaned.range(of: "<\(tag)", options: [.caseInsensitive, .literal]) {
                if let close = cleaned.range(
                    of: "</\(tag)>", options: [.caseInsensitive, .literal], range: open.upperBound..<cleaned.endIndex
                ) {
                    cleaned.removeSubrange(open.lowerBound..<close.upperBound)
                } else {
                    cleaned.removeSubrange(open.lowerBound..<cleaned.endIndex)
                    break
                }
            }
        }
        var result = ""
        result.reserveCapacity(cleaned.count)
        var idx = cleaned.startIndex
        while idx < cleaned.endIndex {
            if cleaned[idx] == "<" {
                if let close = cleaned[idx...].firstIndex(of: ">") {
                    idx = cleaned.index(after: close)
                } else {
                    // No '>' remains anywhere in the suffix — append linearly and break (strictly O(n)).
                    result.append(contentsOf: cleaned[idx...])
                    break
                }
            } else {
                result.append(cleaned[idx])
                idx = cleaned.index(after: idx)
            }
        }
        return result
    }

    private static func decodeBasicEntities(_ text: String) -> String {
        // Decode `&amp;` last so double-encoded sequences such as `&amp;lt;` become `&lt;`, never `<`.
        text
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
    }
}

#if os(macOS)
import AppKit

public extension PasteboardURLTitle {
    private static let urlNameType = NSPasteboard.PasteboardType("public.url-name")
    private static let webURLsWithTitleType = NSPasteboard.PasteboardType("WebURLsWithTitlePboardType")
    private static let maxHTMLBytes = 1_000_000

    static func extract(
        for detected: NSPasteboard.PasteboardType,
        string: String?,
        richHTML: Data?,
        types: [NSPasteboard.PasteboardType],
        on board: any PasteboardReading
    )
    -> String? {
        guard !types.contains(where: { ExclusionRules.concealedTypeMarkers.contains($0.rawValue) }) else {
            return nil
        }
        guard let rawURL = string?.trimmingCharacters(in: .whitespacesAndNewlines),
              !rawURL.isEmpty,
              rawURL.count <= maxCandidateURLCharacters,
              !rawURL.contains(where: \.isWhitespace),
              detected == .URL || rawURL.hasPrefix("http://") || rawURL.hasPrefix("https://"),
              !hasEmbeddedCredentials(rawURL) else
        {
            return nil
        }
        let typeSet = Set(types)
        if typeSet.contains(urlNameType),
           case let .data(data) = board.boundedData(forType: urlNameType, maxBytes: maxTitleBytes),
           let urlName = String(data: data, encoding: .utf8),
           let clean = sanitize(urlName, forURL: rawURL)
        {
            return clean
        }
        if typeSet.contains(webURLsWithTitleType),
           case let .data(data) = board.boundedData(forType: webURLsWithTitleType, maxBytes: maxWebURLsPlistBytes),
           let fromPlist = titleFromWebURLsPlist(data, matching: rawURL),
           let clean = sanitize(fromPlist, forURL: rawURL)
        {
            return clean
        }
        let htmlData: Data? = if let richHTML {
            richHTML
        } else if typeSet.contains(.html),
                  case let .data(data) = board.boundedData(forType: .html, maxBytes: maxHTMLBytes)
        {
            data
        } else {
            nil
        }
        if let htmlData, let fromHTML = titleFromHTMLAnchor(htmlData, matching: rawURL) {
            return fromHTML
        }
        return nil
    }
}
#endif
