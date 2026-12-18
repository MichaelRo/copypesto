// SPDX-License-Identifier: MIT
import Foundation
import ImageIO
import PestoCore
import UniformTypeIdentifiers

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

    /// Decides how raw og:image bytes should be persisted: an animated picture stays animated (as a GIF), anything else
    /// is re-encoded by `thumbnail()`.
    /// Pure function — exposed for unit testing.
    nonisolated static func processOGImageData(_ raw: Data) -> Data? {
        // Scaled and frame-capped, so a card never has to decode a huge animation. A GIF already smaller than its
        // copy is kept as it came; a WebP or PNG animation (what GIPHY sends) is always turned into a GIF.
        if let small = ImageDownsampler.animatedGIF(from: raw, maxPixel: 600, maxFrames: 60),
           !raw.isGIF || small.count <= raw.count
        {
            return small
        }
        if raw.isGIF, raw.count <= maxAnimatedGIFBytes { return raw }
        return URLMetadataFetcher.thumbnail(from: raw, maxBytes: 49_152)
    }

    /// Scales the image down with ImageIO (thread-safe) and compresses as JPEG. Returns nil
    /// if the image can't be decoded or compressed below `maxBytes` at minimum quality.
    nonisolated static func thumbnail(from data: Data, maxBytes: Int) -> Data? {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions) else { return nil }

        let thumbOptions = [
            kCGImageSourceThumbnailMaxPixelSize: 600,
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true
        ] as CFDictionary
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions) else { return nil }

        for quality in [0.75, 0.55, 0.35] as [Double] {
            let dest = NSMutableData()
            guard let sink = CGImageDestinationCreateWithData(
                dest as CFMutableData, UTType.jpeg.identifier as CFString, 1, nil
            ) else { continue }
            CGImageDestinationAddImage(
                sink, cgImage,
                [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary
            )
            guard CGImageDestinationFinalize(sink) else { continue }
            if dest.length <= maxBytes { return dest as Data }
        }
        return nil
    }
}
