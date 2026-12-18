// SPDX-License-Identifier: MIT
import Foundation
import PestoCore

public extension URLMetadataFetcher {
    private nonisolated static let ogImageRegexes: [NSRegularExpression] = [
        #"<meta\s+[^<>]*(?:property|name)=(?:"og:image(?::(?:secure_url|url))?"|'og:image(?::(?:secure_url|url))?')"#
            + #"[^<>]*content=(?:"([^"]+)"|'([^']+)')"#,
        #"<meta\s+[^<>]*content=(?:"([^"]+)"|'([^']+)')[^<>]*(?:property|name)="#
            + #"(?:"og:image(?::(?:secure_url|url))?"|'og:image(?::(?:secure_url|url))?')"#,
        #"<meta\s+[^<>]*(?:name|property)=(?:"twitter:image(?::src)?"|'twitter:image(?::src)?')"#
            + #"[^<>]*content=(?:"([^"]+)"|'([^']+)')"#,
        #"<meta\s+[^<>]*content=(?:"([^"]+)"|'([^']+)')[^<>]*(?:name|property)="#
            + #"(?:"twitter:image(?::src)?"|'twitter:image(?::src)?')"#
    ].compactMap { try? NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }

    private nonisolated static let titleRegexes: [NSRegularExpression] = [
        #"<meta\s+[^<>]*(?:property|name)=(?:"og:title"|'og:title')[^<>]*content=(?:"([^"]+)"|'([^']+)')"#,
        #"<meta\s+[^<>]*content=(?:"([^"]+)"|'([^']+)')[^<>]*(?:property|name)=(?:"og:title"|'og:title')"#,
        #"<title\b[^<>]*>(.*?)</title>"#
    ].compactMap { try? NSRegularExpression(pattern: $0, options: [.caseInsensitive, .dotMatchesLineSeparators]) }

    private nonisolated static let siteNameRegexes: [NSRegularExpression] = [
        #"<meta\s+[^<>]*(?:property|name)=(?:"og:site_name"|'og:site_name')[^<>]*content=(?:"([^"]+)"|'([^']+)')"#,
        #"<meta\s+[^<>]*content=(?:"([^"]+)"|'([^']+)')[^<>]*(?:property|name)=(?:"og:site_name"|'og:site_name')"#
    ].compactMap { try? NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }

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

    private nonisolated static func firstCapturedGroup(
        in html: String,
        using regexes: [NSRegularExpression]
    )
    -> String? {
        let range = NSRange(html.startIndex..., in: html)
        for regex in regexes {
            guard let match = regex.firstMatch(in: html, range: range) else { continue }
            for group in 1..<match.numberOfRanges {
                let nsRange = match.range(at: group)
                if nsRange.location != NSNotFound, let swiftRange = Range(nsRange, in: html) {
                    return String(html[swiftRange])
                }
            }
        }
        return nil
    }

    /// Extracts an image URL from HTML `<meta>` tags (og:image, og:image:url, og:image:secure_url, twitter:image),
    /// resolving relative paths against `baseURL` when provided. Pure function — exposed for unit testing.
    nonisolated static func extractOGImageURL(from html: String, baseURL: URL? = nil) -> URL? {
        let range = NSRange(html.startIndex..., in: html)
        for regex in ogImageRegexes {
            guard let match = regex.firstMatch(in: html, range: range) else { continue }
            for group in 1..<match.numberOfRanges {
                let nsRange = match.range(at: group)
                guard nsRange.location != NSNotFound, let swiftRange = Range(nsRange, in: html) else { continue }
                let raw = String(html[swiftRange]).trimmingCharacters(in: .whitespacesAndNewlines)
                let urlString = decodeHTMLEntities(raw)
                let resolved = URL(string: urlString, relativeTo: baseURL)?.absoluteURL ?? URL(string: urlString)
                if let url = resolved, ["http", "https"].contains(url.scheme?.lowercased() ?? "") {
                    return url
                }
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
        guard let raw = firstCapturedGroup(in: html, using: titleRegexes) else { return nil }
        let candidate = decodeHTMLEntities(raw.trimmingCharacters(in: .whitespacesAndNewlines))
        return candidate.isEmpty ? nil : candidate
    }

    nonisolated static func extractSiteName(from html: String) -> String? {
        guard let raw = firstCapturedGroup(in: html, using: siteNameRegexes) else { return nil }
        let candidate = decodeHTMLEntities(raw.trimmingCharacters(in: .whitespacesAndNewlines))
        return candidate.isEmpty ? nil : candidate
    }

    /// Decides how raw og:image bytes should be persisted: every animated image is freshly re-encoded through
    /// `MediaDecoding.current` (up to `maxAnimatedGIFBytes`), and anything else falls back to a sanitized JPEG
    /// thumbnail. Raw untrusted remote bytes are never returned unmodified.
    nonisolated static func processOGImageData(
        _ raw: Data, decoder: (any MediaDecodeBackend)? = nil
    ) async
    -> Data? {
        let mediaDecoder = decoder ?? MediaDecoding.current
        if let small = await mediaDecoder.animatedGIF(from: raw, maxPixel: 600, maxFrames: 60),
           small.count <= maxAnimatedGIFBytes
        {
            return small
        }
        return await mediaDecoder.thumbnailJPEG(from: raw, maxPixel: 600, maxBytes: 49_152)
    }
}
