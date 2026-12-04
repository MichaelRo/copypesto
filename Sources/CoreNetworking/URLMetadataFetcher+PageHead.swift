// SPDX-License-Identifier: MIT
import Foundation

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

    /// Extracts an image URL from HTML `<meta>` tags (og:image, og:image:secure_url, twitter:image).
    /// Pure function — exposed for unit testing.
    nonisolated static func extractOGImageURL(from html: String) -> URL? {
        let patterns = [
            #"<meta\s+[^>]*property=["']og:image(?::secure_url)?["'][^>]*content=["']([^"']+)["']"#,
            #"<meta\s+[^>]*content=["']([^"']+)["'][^>]*property=["']og:image(?::secure_url)?["']"#,
            #"<meta\s+[^>]*name=["']twitter:image(?::src)?["'][^>]*content=["']([^"']+)["']"#,
            #"<meta\s+[^>]*content=["']([^"']+)["'][^>]*name=["']twitter:image(?::src)?["']"#
        ]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { continue }
            let range = NSRange(html.startIndex..., in: html)
            if let match = regex.firstMatch(in: html, range: range),
               let matchRange = Range(match.range(at: 1), in: html)
            {
                let raw = String(html[matchRange]).trimmingCharacters(in: .whitespacesAndNewlines)
                let urlString = decodeHTMLEntities(raw)
                if let url = URL(string: urlString), ["http", "https"].contains(url.scheme?.lowercased() ?? "") {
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
            #"<meta\s+[^>]*property=["']og:title["'][^>]*content=["']([^"']+)["']"#,
            #"<meta\s+[^>]*content=["']([^"']+)["'][^>]*property=["']og:title["']"#,
            #"<title\b[^>]*>(.*?)</title>"#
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
}
