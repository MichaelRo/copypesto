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
            subject: rule.kind.isAboutSite ? rule.key : String(localized: "A copied text"),
            effect: effect(of: rule.kind),
            detail: detail(of: rule, now: now, calendar: calendar),
            isAboutSite: rule.kind.isAboutSite
        )
    }

    private static func effect(of kind: LearnedSensitivityRule.Kind) -> String {
        switch kind {
        case .coverHost: String(localized: "Covered")
        case .showHost: String(localized: "Shown")
        case .secretValue: String(localized: "Always hidden")
        case .notSecretValue: String(localized: "Never hidden")
        }
    }

    private static func detail(of rule: LearnedSensitivityRule, now: Date, calendar: Calendar) -> String {
        let base = Date.FormatStyle(
            locale: calendar.locale ?? .current, calendar: calendar, timeZone: calendar.timeZone
        )
        let style = calendar.isDate(rule.learnedAt, equalTo: now, toGranularity: .year)
            ? base.month(.abbreviated).day() : base.month(.abbreviated).day().year()
        let date = rule.learnedAt.formatted(style)
        guard let app = rule.sourceAppName, !app.isEmpty else { return String(localized: "Learned \(date)") }
        return String(localized: "Learned \(date) from \(app)")
    }
}
