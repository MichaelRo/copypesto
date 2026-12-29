// SPDX-License-Identifier: MIT
import Foundation
import PestoCore

public extension URLMetadataFetcher {
    private nonisolated static let maxHeadTagBytes = 4096
    private nonisolated static let maxExtractedTitleChars = 1000

    /// Decodes common HTML entities found in scraped tags and attributes. `&amp;` is decoded last to avoid
    /// double-unescaping.
    nonisolated static func decodeHTMLEntities(_ string: String) -> String {
        string
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&#x27;", with: "'")
            .replacingOccurrences(of: "&#X27;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&mdash;", with: "\u{2014}")
            .replacingOccurrences(of: "&#8212;", with: "\u{2014}")
            .replacingOccurrences(of: "&ndash;", with: "\u{2013}")
            .replacingOccurrences(of: "&#8211;", with: "\u{2013}")
            .replacingOccurrences(of: "&middot;", with: "\u{00B7}")
            .replacingOccurrences(of: "&#183;", with: "\u{00B7}")
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&amp;", with: "&")
    }

    internal struct HeadMetadata {
        var ogTitle: String?
        var ogDescription: String?
        var htmlTitle: String?
        var siteName: String?
        var ogImage: String?
        var twitterImage: String?
    }

    internal nonisolated static func scanHeadMetadata(in html: String) -> HeadMetadata {
        let bytes = Array(html.utf8)
        let count = bytes.count
        var result = HeadMetadata()
        var index = 0
        while index < count {
            guard bytes[index] == 0x3C else { // '<'
                index += 1
                continue
            }
            if matchesASCII(bytes, at: index, "<!--") {
                index = skipUntil(bytes, from: index + 4, closing: [0x2D, 0x2D, 0x3E]) ?? count
                continue
            }
            if let next = skipTagBlockIfNeeded(bytes, at: index) {
                index = next
                continue
            }
            if matchesTagName(bytes, at: index + 1, "meta") {
                index = consumeMetaTag(bytes, from: index + 5, into: &result)
            } else if matchesTagName(bytes, at: index + 1, "title") {
                index = consumeTitleTag(bytes, from: index + 6, into: &result)
            } else {
                index += 1
            }
        }
        return result
    }

    private nonisolated static func skipTagBlockIfNeeded(_ bytes: [UInt8], at start: Int) -> Int? {
        if matchesTagName(bytes, at: start + 1, "script") {
            return skipUntilClosingTag(bytes, from: start + 7, closing: "</script") ?? bytes.count
        }
        if matchesTagName(bytes, at: start + 1, "style") {
            return skipUntilClosingTag(bytes, from: start + 6, closing: "</style") ?? bytes.count
        }
        return nil
    }

    private nonisolated static func consumeMetaTag(
        _ bytes: [UInt8], from start: Int, into result: inout HeadMetadata
    )
    -> Int {
        guard let end = findTagEnd(bytes, from: start) else { return start }
        let attrs = parseTagAttributes(bytes, from: start, to: end)
        let key = (attrs["property"] ?? attrs["name"])?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let content = attrs["content"]
        if let key, let content, !content.isEmpty {
            recordMeta(key: key, content: content, into: &result)
        }
        return end + 1
    }

    private nonisolated static func recordMeta(key: String, content: String, into result: inout HeadMetadata) {
        switch key {
        case "og:title":
            if result.ogTitle == nil { result.ogTitle = content }
        case "og:description":
            if result.ogDescription == nil { result.ogDescription = content }
        case "og:site_name":
            if result.siteName == nil { result.siteName = content }
        case "og:image", "og:image:secure_url", "og:image:url":
            if result.ogImage == nil { result.ogImage = content }
        case "twitter:image", "twitter:image:src":
            if result.twitterImage == nil { result.twitterImage = content }
        default:
            break
        }
    }

    private nonisolated static func consumeTitleTag(
        _ bytes: [UInt8], from start: Int, into result: inout HeadMetadata
    )
    -> Int {
        guard let openEnd = findTagEnd(bytes, from: start) else { return start }
        let bodyStart = openEnd + 1
        let closeStart = findClosingTagStart(bytes, from: bodyStart, closing: "</title")
        guard let closeStart else { return bodyStart }
        if result.htmlTitle == nil, closeStart > bodyStart {
            let maxBytes = min(closeStart - bodyStart, maxExtractedTitleChars * 4)
            result.htmlTitle = decodeLossySlice(bytes[bodyStart..<(bodyStart + maxBytes)])
        }
        let closeEnd = findTagEnd(bytes, from: closeStart + 7)
        return (closeEnd ?? closeStart) + 1
    }

    private nonisolated static func findTagEnd(_ bytes: [UInt8], from start: Int) -> Int? {
        let limit = min(bytes.count, start + maxHeadTagBytes)
        var index = start
        while index < limit {
            let byte = bytes[index]
            if byte == 0x3E { return index } // '>'
            if byte == 0x3C { return nil } // unclosed tag before next '<'
            index += 1
        }
        return nil
    }

    private nonisolated static func decodeLossySlice(_ slice: ArraySlice<UInt8>) -> String {
        // swiftlint:disable:next optional_data_string_conversion
        String(decoding: slice, as: UTF8.self)
    }

    private nonisolated static func parseTagAttributes(
        _ bytes: [UInt8],
        from start: Int,
        to end: Int
    )
    -> [String: String] {
        var attrs: [String: String] = [:]
        var index = start
        while index < end {
            while index < end, isASCIIWhitespace(bytes[index]) || bytes[index] == 0x2F {
                index += 1
            }
            let nameStart = index
            while index < end, isASCIIAttrName(bytes[index]) {
                index += 1
            }
            guard index > nameStart else {
                index += 1
                continue
            }
            let name = decodeLossySlice(bytes[nameStart..<index]).lowercased()
            while index < end, isASCIIWhitespace(bytes[index]) {
                index += 1
            }
            guard index < end, bytes[index] == 0x3D else { continue } // '='
            index += 1
            while index < end, isASCIIWhitespace(bytes[index]) {
                index += 1
            }
            guard index < end else { break }
            if let value = readAttributeValue(bytes, index: &index, end: end), attrs[name] == nil {
                attrs[name] = value
            }
        }
        return attrs
    }

    private nonisolated static func readAttributeValue(
        _ bytes: [UInt8],
        index: inout Int,
        end: Int
    )
    -> String? {
        let quote = bytes[index]
        if quote == 0x22 || quote == 0x27 { // '"' or '\''
            index += 1
            let valStart = index
            while index < end, bytes[index] != quote {
                index += 1
            }
            guard index < end else { return nil }
            let value = decodeLossySlice(bytes[valStart..<index])
            index += 1
            return value
        }
        let valStart = index
        while index < end, !isASCIIWhitespace(bytes[index]) {
            index += 1
        }
        return decodeLossySlice(bytes[valStart..<index])
    }

    private nonisolated static func matchesASCII(_ bytes: [UInt8], at start: Int, _ literal: String) -> Bool {
        let target = Array(literal.utf8)
        guard start + target.count <= bytes.count else { return false }
        for offset in 0..<target.count {
            let lhs = bytes[start + offset]
            let lower = (lhs >= 0x41 && lhs <= 0x5A) ? (lhs + 32) : lhs
            if lower != target[offset] { return false }
        }
        return true
    }

    private nonisolated static func matchesTagName(_ bytes: [UInt8], at start: Int, _ name: String) -> Bool {
        let count = name.utf8.count
        guard matchesASCII(bytes, at: start, name) else { return false }
        let after = start + count
        guard after < bytes.count else { return false }
        let next = bytes[after]
        return isASCIIWhitespace(next) || next == 0x3E || next == 0x2F
    }

    private nonisolated static func skipUntil(_ bytes: [UInt8], from start: Int, closing: [UInt8]) -> Int? {
        guard !closing.isEmpty, bytes.count >= closing.count else { return nil }
        let limit = bytes.count - closing.count
        var index = start
        while index <= limit {
            var matched = true
            for offset in 0..<closing.count where bytes[index + offset] != closing[offset] {
                matched = false
                break
            }
            if matched { return index + closing.count }
            index += 1
        }
        return nil
    }

    private nonisolated static func findClosingTagStart(_ bytes: [UInt8], from start: Int, closing: String) -> Int? {
        let length = closing.utf8.count
        guard bytes.count >= length else { return nil }
        var index = start
        let limit = bytes.count - length
        while index <= limit {
            if bytes[index] == 0x3C, matchesASCII(bytes, at: index, closing) {
                let after = index + length
                if after == bytes.count || isASCIIWhitespace(bytes[after]) || bytes[after] == 0x3E {
                    return index
                }
            }
            index += 1
        }
        return nil
    }

    private nonisolated static func skipUntilClosingTag(_ bytes: [UInt8], from start: Int, closing: String) -> Int? {
        guard let closeStart = findClosingTagStart(bytes, from: start, closing: closing) else { return nil }
        var index = closeStart + closing.utf8.count
        while index < bytes.count, bytes[index] != 0x3E {
            index += 1
        }
        return index < bytes.count ? index + 1 : bytes.count
    }

    private nonisolated static func isASCIIWhitespace(_ byte: UInt8) -> Bool {
        byte == 0x20 || byte == 0x09 || byte == 0x0A || byte == 0x0D || byte == 0x0C
    }

    private nonisolated static func isASCIIAttrName(_ byte: UInt8) -> Bool {
        (byte >= 0x41 && byte <= 0x5A)
            || (byte >= 0x61 && byte <= 0x7A)
            || (byte >= 0x30 && byte <= 0x39)
            || byte == 0x2D || byte == 0x5F || byte == 0x3A
    }

    /// Extracts an image URL from HTML `<meta>` tags (og:image, og:image:url, og:image:secure_url, twitter:image),
    /// resolving relative paths against `baseURL` when provided. Pure function — exposed for unit testing.
    nonisolated static func extractOGImageURL(from html: String, baseURL: URL? = nil) -> URL? {
        extractOGImageURL(from: scanHeadMetadata(in: html), baseURL: baseURL)
    }

    internal nonisolated static func extractOGImageURL(from meta: HeadMetadata, baseURL: URL?) -> URL? {
        for raw in [meta.ogImage, meta.twitterImage].compactMap(\.self) {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            let urlString = decodeHTMLEntities(trimmed)
            let resolved = URL(string: urlString, relativeTo: baseURL)?.absoluteURL ?? URL(string: urlString)
            if let url = resolved, ["http", "https"].contains(url.scheme?.lowercased() ?? "") {
                return url
            }
        }
        return nil
    }

    struct ScrapedPageHead: Sendable {
        public let title: String?
        public let siteName: String?
        public let ogImageData: Data?

        public init(title: String?, siteName: String? = nil, ogImageData: Data?) {
            self.title = title
            self.siteName = siteName
            self.ogImageData = ogImageData
        }
    }

    nonisolated static func extractTitle(from html: String) -> String? {
        extractTitle(from: scanHeadMetadata(in: html))
    }

    internal nonisolated static func extractTitle(from meta: HeadMetadata, pageURL: URL? = nil) -> String? {
        guard let raw = meta.ogTitle ?? meta.htmlTitle else { return nil }
        let candidate = decodeHTMLEntities(raw.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !candidate.isEmpty else { return nil }
        if pageURL?.host?.lowercased() == "open.spotify.com",
           let ogDesc = meta.ogDescription,
           let subtitle = spotifySubtitle(from: decodeHTMLEntities(ogDesc), title: candidate)
        {
            return String("\(candidate) — \(subtitle)".prefix(maxExtractedTitleChars))
        }
        return String(candidate.prefix(maxExtractedTitleChars))
    }

    /// Extracts a concise artist/context subtitle from Spotify's structured `og:description` (e.g.
    /// `"Tuna, Ravid Plotnik · Album · Song · 2025"` → `"Tuna, Ravid Plotnik · 2025"`,
    /// `"Artist · 3.3M monthly listeners."` → `"3.3M monthly listeners"`).
    internal nonisolated static func spotifySubtitle(from description: String, title: String) -> String? {
        let trimmed = description.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        var body = trimmed
        if body.lowercased().hasPrefix("listen to "), let dotRange = body.range(of: ". ") {
            body = String(body[dotRange.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let segments = body
            .components(separatedBy: "·")
            .map {
                $0.trimmingCharacters(in: .whitespacesAndNewlines)
                    .trimmingCharacters(in: CharacterSet(charactersIn: "."))
            }
            .filter { !$0.isEmpty }
        guard !segments.isEmpty else { return nil }
        let genericKinds: Set = ["song", "single", "album", "playlist", "episode", "show", "artist", "podcast"]
        let lowerTitle = title.lowercased()
        let meaningful = segments.filter { seg in
            let lower = seg.lowercased()
            return !genericKinds.contains(lower) && !lowerTitle.contains(lower)
        }
        guard !meaningful.isEmpty else { return nil }
        let picked: [String] = if meaningful.count >= 2, let last = meaningful.last, last.count == 4,
                                  last.allSatisfy(\.isNumber)
        {
            [meaningful[0], last]
        } else {
            [meaningful[0]]
        }
        let joined = picked.joined(separator: " · ")
        return joined.isEmpty ? nil : String(joined.prefix(120))
    }

    nonisolated static func extractSiteName(from html: String) -> String? {
        extractSiteName(from: scanHeadMetadata(in: html))
    }

    internal nonisolated static func extractSiteName(from meta: HeadMetadata) -> String? {
        guard let raw = meta.siteName else { return nil }
        let candidate = decodeHTMLEntities(raw.trimmingCharacters(in: .whitespacesAndNewlines))
        guard !candidate.isEmpty else { return nil }
        return String(candidate.prefix(maxExtractedTitleChars))
    }

    /// Decides how raw og:image bytes should be persisted: every animated image is freshly re-encoded through
    /// `MediaDecoding.current` (up to `maxAnimatedGIFBytes`), and anything else falls back to a sanitized JPEG
    /// thumbnail. Raw untrusted remote bytes are never returned unmodified.
    nonisolated static func processOGImageData(
        _ raw: Data, decoder: (any MediaDecodeBackend)? = nil
    ) async
    -> Data? {
        let mediaDecoder = decoder ?? MediaDecoding.current
        if let small = await mediaDecoder.boundedAnimatedGIF(from: raw, maxBytes: maxAnimatedGIFBytes) {
            return small
        }
        return await mediaDecoder.thumbnailJPEG(from: raw, maxPixel: 600, maxBytes: 49_152)
    }
}
