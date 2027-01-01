// SPDX-License-Identifier: MIT
import Foundation

extension LinkShape {
    static func isCanonicalForgeHost(_ bareHost: String) -> Bool {
        let normalized = bareHost.hasPrefix("www.") ? String(bareHost.dropFirst(4)) : bareHost
        return normalized == "github.com" || normalized == "gitlab.com" || hasSubdomainSuffix(normalized, ".ghe.com")
    }

    private static func isSpoofOrNonForgeHost(_ bareHost: String) -> Bool {
        let normalized = bareHost.hasPrefix("www.") ? String(bareHost.dropFirst(4)) : bareHost
        return normalized == "github.blog"
            || hasSubdomainSuffix(normalized, ".github.blog")
            || normalized == "github.io"
            || hasSubdomainSuffix(normalized, ".github.io")
            || normalized.hasPrefix("github.com.")
            || normalized.contains(".github.com.")
            || normalized.hasPrefix("gitlab.com.")
            || normalized.contains(".gitlab.com.")
            || normalized.hasPrefix("ghe.com.")
            || normalized.contains(".ghe.com.")
    }

    private static func isSelfHostedForgeLabel(_ bareHost: String) -> Bool {
        let normalized = bareHost.hasPrefix("www.") ? String(bareHost.dropFirst(4)) : bareHost
        guard !isSpoofOrNonForgeHost(normalized),
              let firstLabel = normalized.split(separator: ".").first else { return false }
        return firstLabel == "github" || firstLabel == "ghe" || firstLabel == "gitlab"
            || firstLabel.hasPrefix("github-") || firstLabel.hasPrefix("ghe-") || firstLabel.hasPrefix("gitlab-")
    }

    private static func isNumericID(_ raw: String) -> Bool {
        (1...9).contains(raw.count) && raw.first != "0" && raw.allSatisfy { $0.isASCII && $0.isNumber }
    }

    private static func isCommitSHA(_ raw: String) -> Bool {
        (7...40).contains(raw.count) && raw.allSatisfy { $0.isASCII && $0.isHexDigit }
    }

    private static func looksLikeReleaseTag(_ raw: String) -> Bool {
        !raw.isEmpty && raw.count <= 48 && raw.contains(where: { $0.isASCII && $0.isNumber })
    }

    private static let pullSubpages: Set<String> = ["files", "commits", "checks", "changes", "conversation"]

    static func parseRepository(host: String, segments: [String], allowLooseDetails: Bool) -> LinkShape? {
        let reserved: Set = [
            "settings", "notifications", "explore", "marketplace", "sponsors", "login", "signup", "features", "pricing"
        ]
        guard segments.count >= 2, !reserved.contains(segments[0].lowercased()) else { return nil }
        let displayHost = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        if !allowLooseDetails, isSpoofOrNonForgeHost(displayHost) { return nil }
        if let gitlab = parseGitLabStyleRepository(
            displayHost: displayHost, segments: segments, allowLooseDetails: allowLooseDetails
        ) {
            return gitlab
        }
        return parseGitHubStyleRepository(
            displayHost: displayHost, segments: segments, allowLooseDetails: allowLooseDetails
        )
    }

    private static func parseGitLabStyleRepository(
        displayHost: String, segments: [String], allowLooseDetails: Bool
    )
    -> LinkShape? {
        guard let dashIdx = segments.firstIndex(of: "-"), dashIdx >= 2, segments.count >= dashIdx + 3 else {
            return nil
        }
        let owner = segments[0..<(dashIdx - 1)].joined(separator: "/")
        let repo = segments[dashIdx - 1]
        let kind = segments[dashIdx + 1].lowercased()
        let target = segments[dashIdx + 2]
        let extraSegments = segments.count - (dashIdx + 3)
        let detail: String? = switch kind {
        case "merge_requests" where isNumericID(target) && extraSegments <= 1: "MR !\(target)"
        case "issues" where isNumericID(target) && extraSegments == 0: "Issue #\(target)"
        case "commit" where isCommitSHA(target) && extraSegments == 0: "Commit \(target.prefix(7))"
        case "releases" where allowLooseDetails: "Release \(target)"
        case "tree" where allowLooseDetails, "blob" where allowLooseDetails:
            segments.dropFirst(dashIdx + 2).prefix(2).joined(separator: "/")
        default: nil
        }
        guard let detail else { return nil }
        return .repository(host: displayHost, owner: owner, repo: repo, detail: detail)
    }

    private static func parseGitHubStyleRepository(
        displayHost: String, segments: [String], allowLooseDetails: Bool
    )
    -> LinkShape? {
        let owner = segments[0]
        let repo = segments[1]
        if segments.count >= 4 {
            let detail = repositoryDetail(
                displayHost: displayHost, segments: segments, allowLooseDetails: allowLooseDetails
            )
            guard let detail else { return nil }
            return .repository(host: displayHost, owner: owner, repo: repo, detail: detail)
        }
        guard allowLooseDetails else { return nil }
        return .repository(host: displayHost, owner: owner, repo: repo, detail: segments.count == 3 ? segments[2] : nil)
    }

    private static func repositoryDetail(
        displayHost: String, segments: [String], allowLooseDetails: Bool
    )
    -> String? {
        switch segments[2].lowercased() {
        case "pull":
            let validPull = isNumericID(segments[3])
                && (segments.count == 4 || (segments.count == 5 && pullSubpages.contains(segments[4].lowercased())))
            if validPull { return "PR #\(segments[3])" }
            if allowLooseDetails {
                return isNumericID(segments[3]) ? "PR #\(segments[3])" : segments.dropFirst(2).prefix(2)
                    .joined(separator: "/")
            }
            return nil
        case "issues":
            if isNumericID(segments[3]) &&
                (allowLooseDetails || (segments.count == 4 && isSelfHostedForgeLabel(displayHost)))
            {
                return "Issue #\(segments[3])"
            }
            return allowLooseDetails ? segments.dropFirst(2).prefix(2).joined(separator: "/") : nil
        case "commit":
            if isCommitSHA(segments[3]) && (allowLooseDetails || segments.count == 4) {
                return "Commit \(segments[3].prefix(7))"
            }
            return allowLooseDetails ? segments.dropFirst(2).prefix(2).joined(separator: "/") : nil
        case "releases" where segments[3].lowercased() == "tag"
            && (allowLooseDetails ? segments.count >= 5 : segments.count == 5):
            let tag = allowLooseDetails ? segments.dropFirst(4).joined(separator: "/") : segments[4]
            return (allowLooseDetails || looksLikeReleaseTag(tag)) ? "Release \(tag)" : nil
        case "tree", "blob":
            return allowLooseDetails ? segments.dropFirst(3).prefix(2).joined(separator: "/") : nil
        default:
            return allowLooseDetails ? segments.dropFirst(2).prefix(2).joined(separator: "/") : nil
        }
    }
}
