// SPDX-License-Identifier: MIT
import Foundation

/// Judges a copy with what Pesto learned on this device, and says what a person's choice teaches (ADR 0090). A rule
/// that
/// hides more may cover a site; a rule that shows a secret matches one exact text and only relaxes the heuristics.
/// Strict admission never asks here: a learned rule never drops a copy.
public enum LearnedSensitivityJudge {
    // MARK: Judging

    /// The secret scan of a text, with the person's choices about this exact text (`contentHash` is the clip's stored,
    /// keyed hash). The relaxed scan runs only when the plain one found something, so a copy no rule concerns costs
    /// one set lookup.
    public static func secret(
        in text: String, contentHash: String?, rules: LearnedSensitivityRules
    )
    -> SensitiveContentDetector.Result? {
        guard let contentHash, !rules.isEmpty else { return SensitiveContentDetector.detect(in: text) }
        if rules.contains(.secretValue, contentHash) { return SensitiveContentDetector.markedSecret }
        guard let found = SensitiveContentDetector.detect(in: text) else { return nil }
        guard rules.contains(.notSecretValue, contentHash) else { return found }
        return SensitiveContentDetector.detect(in: text, relaxingHeuristics: true)
    }

    /// Whether a link (or the page a picture came from) is covered. The built-in list and host stems always win; a
    /// covered site is covered; a shown site skips the address and page words (its pictures are still screened);
    /// anything else is the detector's own answer.
    public static func isExplicitLink(
        _ urlString: String, metadata: NSFWURLDetector.LinkPreviewSignals? = nil, rules: LearnedSensitivityRules
    )
    -> Bool {
        guard !rules.isEmpty, let host = host(of: urlString) else {
            return NSFWURLDetector.isExplicit(urlString: urlString, metadata: metadata)
        }
        if NSFWURLDetector.isBuiltInExplicit(host: host) { return true }
        if rules.contains(.coverHost, host) { return true }
        if rules.contains(.showHost, host) { return false }
        return NSFWURLDetector.isExplicit(urlString: urlString, metadata: metadata)
    }

    /// The host for a site typed by hand: an address or a bare host name.
    public static func siteKey(from typed: String) -> String? {
        let trimmed = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains(" ") else { return nil }
        // One normalizer for both, so a typed `www.site.example` is keyed as a link from it is compared.
        // A bare host is read as a network-path reference, so no address is assembled from parts.
        let key = trimmed.contains("://") ? host(of: trimmed) : URLComponents(string: "//" + trimmed)?.host
            .flatMap(normalizedHost)
        return key.flatMap { $0.contains(".") ? $0 : nil }
    }

    /// The host a site rule is keyed by: lowercased, without a leading `www.` or a trailing dot.
    public static func host(of urlString: String) -> String? {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), url.scheme != nil, let host = url.host else { return nil }
        return normalizedHost(host)
    }

    private static func normalizedHost(_ raw: String) -> String? {
        var host = raw.lowercased()
        if host.hasSuffix(".") { host.removeLast() }
        if host.hasPrefix("www.") { host.removeFirst(4) }
        return host.isEmpty ? nil : host
    }

    /// Whether new copies from this app arrive covered (ADR 0093). Never drops a copy: the caller only flags it.
    public static func coversApp(bundleID: String?, rules: LearnedSensitivityRules) -> Bool {
        guard let bundleID, !rules.isEmpty else { return false }
        return rules.contains(.coverApp, bundleID)
    }

    // MARK: Teaching

    /// Always Cover Clips from an App, or the same rule added by hand in Settings. Only an explicit command teaches it.
    public static func change(
        coveringAppWithBundleID bundleID: String, appName: String?, rules: LearnedSensitivityRules, at date: Date
    )
    -> LearnedRuleChange {
        let trimmed = bundleID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !rules.contains(.coverApp, trimmed) else { return .none }
        return LearnedRuleChange(
            added: [LearnedSensitivityRule(kind: .coverApp, key: trimmed, learnedAt: date, sourceAppName: appName)],
            removed: []
        )
    }

    /// A site added by hand in Settings: the same Cover this site a Mark as Sensitive on a link teaches.
    public static func change(
        coveringSite site: String, rules: LearnedSensitivityRules, at date: Date
    )
    -> LearnedRuleChange {
        guard let host = siteKey(from: site) else { return .none }
        let existing = rules.rules(about: host, sites: true)
        if existing.contains(where: { $0.kind == .coverHost }) { return .none }
        return LearnedRuleChange(
            added: [LearnedSensitivityRule(kind: .coverHost, key: host, learnedAt: date)], removed: existing
        )
    }

    /// Mark as Sensitive or Mark as Not Sensitive on a link. Not Sensitive on a site the built-in list or a host stem
    /// flags teaches nothing; on a site the address words flagged it teaches Show this site; otherwise it only takes
    /// back a Cover this site the person no longer wants.
    public static func change(
        markingLink urlString: String, sensitive: Bool, rules: LearnedSensitivityRules,
        at date: Date, sourceAppName: String?
    )
    -> LearnedRuleChange {
        guard let host = host(of: urlString) else { return .none }
        let existing = rules.rules(about: host, sites: true)
        if sensitive {
            if existing.contains(where: { $0.kind == .coverHost }) { return .none }
            return LearnedRuleChange(
                added: [LearnedSensitivityRule(
                    kind: .coverHost, key: host, learnedAt: date, sourceAppName: sourceAppName
                )],
                removed: existing
            )
        }
        let covers = existing.filter { $0.kind == .coverHost }
        let flaggedByWords = !NSFWURLDetector.isBuiltInExplicit(host: host)
            && NSFWURLDetector.isExplicit(urlString: urlString)
        guard flaggedByWords, !existing.contains(where: { $0.kind == .showHost }) else {
            return LearnedRuleChange(added: [], removed: covers)
        }
        return LearnedRuleChange(
            added: [LearnedSensitivityRule(kind: .showHost, key: host, learnedAt: date, sourceAppName: sourceAppName)],
            removed: covers
        )
    }

    /// Treat as Secret: this exact text is masked from now on.
    public static func change(
        hidingTextWithHash contentHash: String, rules: LearnedSensitivityRules, at date: Date, sourceAppName: String?
    )
    -> LearnedRuleChange {
        let existing = rules.rules(about: contentHash, sites: false)
        if existing.contains(where: { $0.kind == .secretValue }) { return .none }
        return LearnedRuleChange(
            added: [LearnedSensitivityRule(
                kind: .secretValue, key: contentHash, learnedAt: date, sourceAppName: sourceAppName
            )],
            removed: existing
        )
    }

    /// Not a Secret: forgets Treat as Secret for this text, and when a heuristic would mask it again, teaches the
    /// heuristics to skip it. Nothing is taught when only a hard matcher would; the caller refuses that case.
    public static func change(
        showingTextWithHash contentHash: String, heuristicsFlagIt: Bool, rules: LearnedSensitivityRules,
        at date: Date, sourceAppName: String?
    )
    -> LearnedRuleChange {
        let existing = rules.rules(about: contentHash, sites: false)
        let hidden = existing.filter { $0.kind == .secretValue }
        guard heuristicsFlagIt, !existing.contains(where: { $0.kind == .notSecretValue }) else {
            return LearnedRuleChange(added: [], removed: hidden)
        }
        return LearnedRuleChange(
            added: [LearnedSensitivityRule(
                kind: .notSecretValue, key: contentHash, learnedAt: date, sourceAppName: sourceAppName
            )],
            removed: hidden
        )
    }
}
