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

    @Test("an app rule names the app, and only a text rule carries its hash, for Show")
    func whenAnAppRule_thenItNamesTheApp() {
        let named = LearnedSensitivityRule(
            kind: .coverApp, key: "com.example.chat", learnedAt: date(2026, 12, 2), sourceAppName: "Chat"
        )
        let unnamed = LearnedSensitivityRule(kind: .coverApp, key: "com.example.chat", learnedAt: date(2026, 12, 2))
        let text = LearnedSensitivityRule(kind: .secretValue, key: "a1b2", learnedAt: date(2026, 12, 2))

        let row = LearnedRuleRow.row(for: named, now: date(2026, 12, 3), calendar: calendar)

        #expect(row.subject == "Chat")
        #expect(row.effect == "Always covered")
        #expect(row.detail == "Learned Dec 2")
        #expect(row.isAboutApp && !row.isAboutSite && row.textHash == nil)
        #expect(LearnedRuleRow.row(for: unnamed, now: date(2026, 12, 3), calendar: calendar).subject
            == "com.example.chat")
        #expect(LearnedRuleRow.row(for: text, now: date(2026, 12, 3), calendar: calendar).textHash == "a1b2")
    }

    @Test("an app, a site and a text with the same key are three rules, and an app rule hides")
    func whenSameKeyAcrossFamilies_thenRulesDoNotCollide() {
        let rules = LearnedSensitivityRules([
            LearnedSensitivityRule(kind: .coverApp, key: "same", learnedAt: date(2026, 1, 1)),
            LearnedSensitivityRule(kind: .coverHost, key: "same", learnedAt: date(2026, 1, 2)),
            LearnedSensitivityRule(kind: .secretValue, key: "same", learnedAt: date(2026, 1, 3))
        ])

        #expect(rules.all.count == 3)
        #expect(LearnedSensitivityRule.Kind.coverApp.hides)
        #expect(rules.rules(aboutApp: "same").count == 1)
        #expect(rules.rules(about: "same", sites: true).count == 1)
        #expect(rules.rules(about: "same", sites: false).count == 1)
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
