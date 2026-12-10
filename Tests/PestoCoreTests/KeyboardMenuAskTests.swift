// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore

@Suite("The keyboard narrows its set by what a question asked for (ADR 0116)")
struct KeyboardMenuAskTests {
    private let now: Date
    private let calendar: Calendar

    init() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Lisbon"))
        self.calendar = calendar
        now = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 10, hour: 9)))
    }

    private func clip(
        _ text: String, _ kind: ClipboardType = .text, hoursAgo: Double = 1, title: String? = nil,
        recognizedText: String? = nil
    )
    -> QuickInsertEntry {
        QuickInsertEntry(
            id: UUID(), section: .recent, kind: kind, title: title ?? text, text: text, expandsOnInsert: false,
            date: now.addingTimeInterval(-hoursAgo * 3600), recognizedText: recognizedText
        )
    }

    private func menu(_ entries: [QuickInsertEntry]) -> KeyboardMenu {
        KeyboardMenu(hasFullAccess: true, now: now) { QuickInsertSet(createdAt: now, entries: entries) }
    }

    private func asked(
        _ menu: KeyboardMenu, keywords: String = "", types: [ClipboardType] = [], range: SearchDateFilter = .all
    )
    -> [String] {
        menu.entries(keywords: keywords, types: types, range: range, now: now, calendar: calendar).map(\.text)
    }

    @Test("a kind alone keeps only clips of that kind, newest first")
    func whenOnlyAKindIsAsked_thenOnlyThatKindNewestFirst() {
        let set = menu([
            clip("https://old.example", .url, hoursAgo: 30), clip("notes"),
            clip("https://new.example", .url, hoursAgo: 2)
        ])
        #expect(asked(set, types: [.url]) == ["https://new.example", "https://old.example"])
    }

    @Test("several kinds keep a clip of any of them")
    func whenSeveralKindsAreAsked_thenAnyOfThemMatches() {
        let set = menu([clip("#2F7A49", .color), clip("let x = 1", .code), clip("plain")])
        #expect(Set(asked(set, types: [.color, .code])) == ["#2F7A49", "let x = 1"])
    }

    @Test("the past 7 days keep a clip from six days ago and drop one from eight")
    func whenTheWeekIsAsked_thenTheSevenDayEdgeHolds() {
        let set = menu([clip("six days", hoursAgo: 6 * 24), clip("eight days", hoursAgo: 8 * 24)])
        #expect(asked(set, range: .week) == ["six days"])
    }

    @Test("yesterday runs from its midnight to today's: the first second counts, today's midnight does not")
    func whenYesterdayIsAsked_thenItsMidnightsAreTheEdges() throws {
        let today = calendar.startOfDay(for: now)
        let yesterday = try #require(calendar.date(byAdding: .day, value: -1, to: today))
        let hours = { (date: Date) in self.now.timeIntervalSince(date) / 3600 }
        let set = menu([
            clip("first second of yesterday", hoursAgo: hours(yesterday)),
            clip("today's midnight", hoursAgo: hours(today)),
            clip("before yesterday", hoursAgo: hours(yesterday) + 0.01)
        ])
        #expect(asked(set, range: .yesterday) == ["first second of yesterday"])
    }

    @Test("today starts at midnight and also keeps a clip dated a little ahead of the clock")
    func whenTodayIsAsked_thenItHasNoUpperEdge() {
        let set = menu([
            clip("this morning", hoursAgo: 8.5), clip("last night", hoursAgo: 9.5),
            clip("from a clock ahead", hoursAgo: -0.1)
        ])
        #expect(asked(set, range: .today) == ["from a clock ahead", "this morning"])
    }

    @Test("a custom range ends before the day after it")
    func whenACustomRangeIsAsked_thenItsEndIsExclusive() throws {
        let start = try #require(calendar.date(byAdding: .day, value: -3, to: calendar.startOfDay(for: now)))
        let range = SearchDateFilter.customRange(from: start, to: start, calendar: calendar)
        let end = try #require(range.interval(now: now, calendar: calendar)?.end)
        let set = menu([
            clip("that day", hoursAgo: now.timeIntervalSince(start) / 3600 - 12),
            clip("the next midnight", hoursAgo: now.timeIntervalSince(end) / 3600)
        ])
        #expect(asked(set, range: range) == ["that day"])
    }

    @Test("keywords search as the search page does, a title starting with them first")
    func whenKeywordsAreAsked_thenTheyMatchLikeTheSearchPage() {
        let set = menu([
            clip("12 Basil Lane", title: "Home address"), clip("Address book export"),
            clip("a picture", .image, recognizedText: "Ship to this address")
        ])
        #expect(asked(set, keywords: "address") == ["Address book export", "12 Basil Lane", "a picture"])
    }

    @Test("keywords, a kind and a range must all hold together")
    func whenEverythingIsAsked_thenAllMustMatch() {
        let set = menu([
            clip("https://maps.example/address", .url, hoursAgo: 3 * 24),
            clip("address as text", hoursAgo: 3 * 24),
            clip("https://maps.example/address-old", .url, hoursAgo: 20 * 24),
            clip("https://example.com", .url, hoursAgo: 2)
        ])
        #expect(asked(set, keywords: "address", types: [.url], range: .week) == ["https://maps.example/address"])
    }

    @Test("a question that found nothing to filter by keeps every clip, newest first")
    func whenNothingIsAsked_thenEveryClipNewestFirst() {
        let set = menu([clip("older", hoursAgo: 5), clip("newer", hoursAgo: 1)])
        #expect(asked(set) == ["newer", "older"])
    }

    @Test("nothing matches when no clip holds what was asked")
    func whenNoClipMatches_thenNothing() {
        let set = menu([clip("tea", hoursAgo: 1)])
        #expect(asked(set, keywords: "tea", types: [.image]).isEmpty)
        #expect(asked(set, keywords: "coffee").isEmpty)
    }

    @Test("keywords still ignore Hebrew niqqud and final forms")
    func whenHebrewKeywordsAreAsked_thenNormalizationHolds() {
        let set = menu([clip("שָׁלוֹם עוֹלָם")])
        #expect(asked(set, keywords: "שלומ") == ["שָׁלוֹם עוֹלָם"])
    }

    @Test("a clip the set lists twice is returned once")
    func whenTheSetRepeatsAClip_thenItIsReturnedOnce() {
        let twice = clip("https://example.com", .url)
        #expect(asked(menu([twice, twice]), types: [.url]).count == 1)
        #expect(asked(menu([twice, twice]), keywords: "example").count == 1)
    }

    @Test("a locked set answers nothing")
    func whenTheSetIsLocked_thenNothing() {
        let locked = KeyboardMenu(hasFullAccess: true, now: now) {
            QuickInsertSet(createdAt: now, entries: [clip("tea")], isLocked: true)
        }
        #expect(asked(locked).isEmpty)
    }

    @Test("the menu carries the set's Apple Intelligence switch, and offers no model without Full Access or a set")
    func whenTheSetCarriesTheSwitch_thenTheMenuDoes() {
        let on = KeyboardMenu(hasFullAccess: true, now: now) {
            QuickInsertSet(createdAt: now, entries: [clip("tea")], asksWithModel: true)
        }
        let off = KeyboardMenu(hasFullAccess: true, now: now) { QuickInsertSet(createdAt: now, entries: [clip("tea")]) }
        let restricted = KeyboardMenu(hasFullAccess: false, now: now) {
            QuickInsertSet(createdAt: now, entries: [clip("tea")], asksWithModel: true)
        }
        let none = KeyboardMenu(hasFullAccess: true, now: now) { nil }
        #expect(on.asksWithModel)
        #expect(!off.asksWithModel)
        #expect(!restricted.asksWithModel)
        #expect(!none.asksWithModel)
    }
}
