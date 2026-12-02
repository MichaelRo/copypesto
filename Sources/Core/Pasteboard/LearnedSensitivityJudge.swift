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
    /// covered site is covered; a shown site skips the address words; anything else is the detector's own answer.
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

    /// A site the person showed: a link to it is not covered by its page's words or its page's picture either. A
    /// picture copied from it is still shown to the on-device model.
    public static func isShownSite(_ urlString: String, rules: LearnedSensitivityRules) -> Bool {
        guard !rules.isEmpty, let host = host(of: urlString) else { return false }
        return rules.contains(.showHost, host) && !NSFWURLDetector.isBuiltInExplicit(host: host)
    }

    /// The host a site rule is keyed by: lowercased, without a leading `www.` or a trailing dot.
    public static func host(of urlString: String) -> String? {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed), url.scheme != nil,
              var host = url.host?.lowercased(), !host.isEmpty else { return nil }
        if host.hasSuffix(".") { host.removeLast() }
        if host.hasPrefix("www.") { host.removeFirst(4) }
        return host.isEmpty ? nil : host
    }

    // MARK: Teaching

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
