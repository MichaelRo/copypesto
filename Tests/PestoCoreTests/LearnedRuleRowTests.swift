// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore

@Suite("How Settings lists a learned rule (ADR 0090)")
struct LearnedRuleRowTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        calendar.locale = Locale(identifier: "en_US")
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: 12)) ?? .distantPast
    }

    @Test("a text rule never shows its key, only that it is a copied text and the app it came from")
    func whenATextRule_thenItsKeyIsNeverShown() {
        let rule = LearnedSensitivityRule(
            kind: .secretValue, key: "a1b2c3d4", learnedAt: date(2026, 12, 2), sourceAppName: "Terminal"
        )

        let row = LearnedRuleRow.row(for: rule, now: date(2026, 12, 3), calendar: calendar)

        #expect(row.subject == "A copied text")
        #expect(row.effect == "Always hidden")
        #expect(row.detail == "Learned Dec 2 from Terminal")
        #expect(!row.accessibilityLabel.contains("a1b2c3d4"))
        #expect(!row.isAboutSite)
    }

    @Test("a site rule names its host, and a rule from an earlier year names the year")
    func whenASiteRuleFromLastYear_thenItNamesHostAndYear() {
        let rule = LearnedSensitivityRule(kind: .showHost, key: "news.example", learnedAt: date(2025, 3, 9))

        let row = LearnedRuleRow.row(for: rule, now: date(2026, 12, 3), calendar: calendar)

        #expect(row.subject == "news.example")
        #expect(row.effect == "Shown")
        #expect(row.detail == "Learned Mar 9, 2025")
        #expect(row.isAboutSite)
    }

    @Test("rows are listed newest first")
    func whenSeveralRules_thenNewestFirst() {
        let rules = LearnedSensitivityRules([
            LearnedSensitivityRule(kind: .coverHost, key: "old.example", learnedAt: date(2026, 1, 1)),
            LearnedSensitivityRule(kind: .notSecretValue, key: "ff00", learnedAt: date(2026, 6, 1))
        ])

        let rows = LearnedRuleRow.rows(of: rules, now: date(2026, 12, 3), calendar: calendar)

        #expect(rows.map(\.effect) == ["Never hidden", "Covered"])
    }
}
