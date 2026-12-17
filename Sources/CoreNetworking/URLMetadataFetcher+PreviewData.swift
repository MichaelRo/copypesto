// SPDX-License-Identifier: MIT
import Foundation
import ImageIO
import PestoCore
import UniformTypeIdentifiers

public extension URLMetadataFetcher {
    /// Decodes common HTML entities found in scraped tags and attributes.
    nonisolated static func decodeHTMLEntities(_ string: String) -> String {
        string
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&amp;", with: "&")
    }

    /// Extracts an image URL from HTML `<meta>` tags (og:image, og:image:url, og:image:secure_url, twitter:image),
    /// resolving relative paths against `baseURL` when provided. Pure function — exposed for unit testing.
    nonisolated static func extractOGImageURL(from html: String, baseURL: URL? = nil) -> URL? {
        let patterns = [
            #"<meta\s+[^<>]*property=["']og:image(?::(?:secure_url|url))?["'][^<>]*content=["']([^"']+)["']"#,
            #"<meta\s+[^<>]*content=["']([^"']+)["'][^<>]*property=["']og:image(?::(?:secure_url|url))?["']"#,
            #"<meta\s+[^<>]*name=["']twitter:image(?::src)?["'][^<>]*content=["']([^"']+)["']"#,
            #"<meta\s+[^<>]*content=["']([^"']+)["'][^<>]*name=["']twitter:image(?::src)?["']"#
        ]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { continue }
            let range = NSRange(html.startIndex..., in: html)
            if let match = regex.firstMatch(in: html, range: range),
               let matchRange = Range(match.range(at: 1), in: html)
            {
                let raw = String(html[matchRange]).trimmingCharacters(in: .whitespacesAndNewlines)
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
        public let ogImageData: Data?

        public init(title: String?, ogImageData: Data?) {
            self.title = title
            self.ogImageData = ogImageData
        }
    }

    nonisolated static func extractTitle(from html: String) -> String? {
        let patterns = [
            #"<meta\s+[^<>]*property=["']og:title["'][^<>]*content=["']([^"']+)["']"#,
            #"<meta\s+[^<>]*content=["']([^"']+)["'][^<>]*property=["']og:title["']"#,
            #"<title\b[^<>]*>(.*?)</title>"#
        ]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(
                pattern: pattern,
                options: [.caseInsensitive, .dotMatchesLineSeparators]
            ) else { continue }
            let range = NSRange(html.startIndex..., in: html)
            if let match = regex.firstMatch(in: html, range: range),
               let matchRange = Range(match.range(at: 1), in: html)
            {
                let raw = String(html[matchRange]).trimmingCharacters(in: .whitespacesAndNewlines)
                let candidate = decodeHTMLEntities(raw)
                if !candidate.isEmpty {
                    return candidate
                }
            }
        }
        return nil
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
