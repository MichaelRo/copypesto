// SPDX-License-Identifier: MIT
import Foundation

/// Produces a stable canonical URL for link-preview deduplication and cache keying without collapsing case-sensitive
/// paths or real query identifiers.
public enum URLCanonicalizer {
    private static let trackingParameters: Set<String> = [
        "fbclid", "gclid", "dclid", "msclkid", "srsltid",
        "ved", "ei", "sa", "usg", "opi", "sca_esv",
        "igsh", "si", "_ga", "_gl", "mc_cid", "mc_eid"
    ]

    public static func canonicalize(_ url: URL) -> URL {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: true),
              let scheme = components.scheme?.lowercased(),
              let host = components.host?.lowercased(), !host.isEmpty else
        {
            return url
        }
        components.scheme = scheme
        components.host = host
        components.fragment = nil

        if (scheme == "http" && components.port == 80) || (scheme == "https" && components.port == 443) {
            components.port = nil
        }

        if components.percentEncodedPath.isEmpty {
            components.percentEncodedPath = "/"
        }

        if let items = components.percentEncodedQueryItems {
            let kept = items.filter { !isTrackingParameter($0.name.removingPercentEncoding ?? $0.name) }
            if kept.count != items.count {
                components.percentEncodedQueryItems = kept.isEmpty ? nil : kept
            }
        }

        return components.url ?? url
    }

    private static func isTrackingParameter(_ name: String) -> Bool {
        let lower = name.lowercased()
        return lower.hasPrefix("utm_") || trackingParameters.contains(lower)
    }
}
