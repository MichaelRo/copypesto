// SPDX-License-Identifier: MIT
import Foundation

/// How Settings lists one learned rule (ADR 0090), on the Mac and on iOS: a site by its name, a text as "A copied
/// text" with the app it came from, never its content.
public struct LearnedRuleRow: Identifiable, Sendable, Equatable {
    public let id: String
    public let subject: String
    public let effect: String
    public let detail: String
    public let isAboutSite: Bool
    public let isAboutApp: Bool
    /// The keyed content hash of a text rule, which Show looks up in the live history (ADR 0093); nil for a site or an
    /// app.
    public let textHash: String?

    public var symbolName: String {
        isAboutSite ? "globe" : isAboutApp ? "app.badge" : "text.alignleft"
    }

    public var accessibilityLabel: String {
        "\(subject), \(effect), \(detail)"
    }

    /// Newest first: the rule just taught is the one a person comes to look for.
    public static func rows(
        of rules: LearnedSensitivityRules, now: Date = Date(), calendar: Calendar = .current
    )
    -> [LearnedRuleRow] {
        rules.all.sorted { $0.learnedAt > $1.learnedAt }.map { row(for: $0, now: now, calendar: calendar) }
    }

    static func row(for rule: LearnedSensitivityRule, now: Date, calendar: Calendar) -> LearnedRuleRow {
        LearnedRuleRow(
            id: rule.id,
            subject: subject(of: rule),
            effect: effect(of: rule.kind),
            detail: detail(of: rule, now: now, calendar: calendar),
            isAboutSite: rule.kind.isAboutSite,
            isAboutApp: rule.kind.isAboutApp,
            textHash: rule.kind.isAboutSite || rule.kind.isAboutApp ? nil : rule.key
        )
    }

    private static func subject(of rule: LearnedSensitivityRule) -> String {
        if rule.kind.isAboutSite { return rule.key }
        if rule.kind.isAboutApp { return rule.sourceAppName.flatMap { $0.isEmpty ? nil : $0 } ?? rule.key }
        return String(localized: "A copied text")
    }

    private static func effect(of kind: LearnedSensitivityRule.Kind) -> String {
        switch kind {
        case .coverHost: String(localized: "Covered")
        case .showHost: String(localized: "Shown")
        case .secretValue: String(localized: "Always hidden")
        case .notSecretValue: String(localized: "Never hidden")
        case .coverApp: String(localized: "Always covered")
        }
    }

    private static func detail(of rule: LearnedSensitivityRule, now: Date, calendar: Calendar) -> String {
        let base = Date.FormatStyle(
            locale: calendar.locale ?? .current, calendar: calendar, timeZone: calendar.timeZone
        )
        let style = calendar.isDate(rule.learnedAt, equalTo: now, toGranularity: .year)
            ? base.month(.abbreviated).day() : base.month(.abbreviated).day().year()
        let date = rule.learnedAt.formatted(style)
        guard !rule.kind.isAboutApp, let app = rule.sourceAppName,
              !app.isEmpty else { return String(localized: "Learned \(date)") }
        return String(localized: "Learned \(date) from \(app)")
    }
}
