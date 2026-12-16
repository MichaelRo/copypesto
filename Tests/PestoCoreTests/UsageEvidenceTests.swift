// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore

@Suite("Usage evidence: counts by day for the past two weeks, nothing else")
struct UsageEvidenceTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Berlin") ?? .gmt
        return calendar
    }()

    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func daysAgo(_ days: Int) -> Date {
        calendar.date(byAdding: .day, value: -days, to: now) ?? now
    }

    @Test("counts and active days cover the past 14 days")
    func whenRecordedOnSeveralDays_thenCountsAndDaysAdd() {
        var evidence = UsageEvidence()
        evidence.record(.remoteCopySkipped, at: daysAgo(0), calendar: calendar)
        evidence.record(.remoteCopySkipped, at: daysAgo(0), calendar: calendar)
        evidence.record(.remoteCopySkipped, at: daysAgo(3), calendar: calendar)
        evidence.record(.remoteCopySkipped, at: daysAgo(13), calendar: calendar)

        #expect(evidence.count(of: .remoteCopySkipped, now: now, calendar: calendar) == 4)
        #expect(evidence.activeDays(of: .remoteCopySkipped, now: now, calendar: calendar) == 3)
        #expect(evidence.count(of: .shelfOpenedFromMenuBar, now: now, calendar: calendar) == 0)
    }

    @Test("a day 14 or more days ago neither counts nor stays stored")
    func whenOlderThanTheWindow_thenDroppedAndNotCounted() {
        var evidence = UsageEvidence()
        evidence.record(.shelfOpenedFromMenuBar, at: daysAgo(14), calendar: calendar)
        evidence.record(.shelfOpenedFromMenuBar, at: daysAgo(20), calendar: calendar)
        #expect(evidence.count(of: .shelfOpenedFromMenuBar, now: now, calendar: calendar) == 0)

        evidence.record(.shelfOpenedFromMenuBar, at: now, calendar: calendar)
        #expect(evidence.storedDayCount == 1, "old days must be pruned on every write")
    }

    @Test("a threshold needs both the count and the number of different days")
    func whenThresholdAsked_thenBothConditionsHold() {
        var evidence = UsageEvidence()
        for _ in 0..<5 {
            evidence.record(.shelfOpenedFromMenuBar, at: now, calendar: calendar)
        }
        #expect(!evidence.meets(.shelfOpenedFromMenuBar, count: 5, days: 3, now: now, calendar: calendar))

        evidence.record(.shelfOpenedFromMenuBar, at: daysAgo(1), calendar: calendar)
        evidence.record(.shelfOpenedFromMenuBar, at: daysAgo(2), calendar: calendar)
        #expect(evidence.meets(.shelfOpenedFromMenuBar, count: 5, days: 3, now: now, calendar: calendar))
    }

    @Test("what is stored is kinds, day numbers, counts and choice names: no content, clip, app or time of day")
    func whenEncoded_thenOnlyCountsAndChoiceNames() throws {
        var evidence = UsageEvidence()
        evidence.record(.remoteCopySkipped, at: now, calendar: calendar)
        evidence.markSeen("remoteCopies")

        let data = try JSONEncoder().encode(evidence)
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(Set(object.keys) == ["counts", "seen"])
        let counts = try #require(object["counts"] as? [String: [[String: Int]]])
        #expect(Set(counts.keys) == ["remoteCopySkipped"])
        #expect(counts.values.allSatisfy { $0.allSatisfy { Set($0.keys) == ["day", "count"] } })
        #expect(object["seen"] as? [String] == ["remoteCopies"])
    }

    @Test("a kind an older or newer build wrote is ignored, and damaged data reads as empty")
    func whenStoredDataIsUnknownOrDamaged_thenReadSafely() throws {
        let unknown = Data(#"{"counts":{"somethingNew":[{"day":1,"count":2}]},"seen":["x"]}"#.utf8)
        let evidence = try JSONDecoder().decode(UsageEvidence.self, from: unknown)
        #expect(evidence.count(of: .remoteCopySkipped, now: now, calendar: calendar) == 0)
        #expect(evidence.hasSeen("x"))

        let defaults = ThrowawayDefaults.make()
        defaults.set("not json", for: Setting.usageEvidence)
        #expect(UsageEvidenceStore(defaults: defaults).evidence == UsageEvidence())
    }

    @Test("the store records, marks rows seen, and wipes")
    func whenStored_thenRecordsAndWipes() {
        let defaults = ThrowawayDefaults.make()
        let store = UsageEvidenceStore(defaults: defaults, calendar: calendar)
        store.record(.remoteCopySkipped, at: now)
        store.record(.remoteCopySkipped, at: now)
        store.markSeen("linkPreviews")

        #expect(store.evidence.count(of: .remoteCopySkipped, now: now, calendar: calendar) == 2)
        #expect(store.evidence.hasSeen("linkPreviews"))

        store.wipe()
        #expect(store.evidence == UsageEvidence())
        #expect(!defaults.hasValue(for: Setting.usageEvidence))
    }

    @Test("copies counted at the same time from many places are all kept")
    func whenRecordedConcurrently_thenNoUpdateIsLost() async {
        let store = UsageEvidenceStore(defaults: ThrowawayDefaults.make(), calendar: calendar)
        let now = now
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<200 {
                group.addTask { store.record(.remoteCopySkipped, at: now) }
            }
        }
        #expect(store.evidence.count(of: .remoteCopySkipped, now: now, calendar: calendar) == 200)
    }

    @Test("the evidence is per device: listed in Setting, never in the settings export")
    func whenExported_thenEvidenceStaysBehind() {
        #expect(Setting.allNames.contains(Setting.usageEvidence.name))
        #expect(!SettingsBackupManager.backupKeys.contains(Setting.usageEvidence.name))
    }

    @Test("wiping suggestions empties the ledger, the decline count and the evidence together")
    func whenSuggestionsWiped_thenAllThreeAreEmpty() {
        let defaults = ThrowawayDefaults.make()
        defaults.set("ledger", for: Setting.shelfSuggestionLedger)
        defaults.set(3, for: Setting.shelfSuggestionDeclines)
        UsageEvidenceStore(defaults: defaults).record(.shelfOpenedByShortcut, at: now)

        SuggestionWipe.wipe(defaults: defaults)

        #expect(defaults.value(for: Setting.shelfSuggestionLedger).isEmpty)
        #expect(defaults.value(for: Setting.shelfSuggestionDeclines) == 0)
        #expect(UsageEvidenceStore(defaults: defaults).evidence == UsageEvidence())
    }
}

@Suite("Shelf openings count toward usage evidence")
struct ShelfOpenEvidenceTests {
    @Test("the shortcut and the menu bar count; links, scripts and Pesto's own routes do not")
    func whenOpened_thenOnlyThePersonsTwoWaysCount() {
        #expect(ShelfOpenSource.hotkey.evidenceKind == .shelfOpenedByShortcut)
        #expect(ShelfOpenSource.statusMenu.evidenceKind == .shelfOpenedFromMenuBar)
        for source in [ShelfOpenSource.link, .script, .intent, .internalRoute] {
            #expect(source.evidenceKind == nil)
        }
    }
}

@Suite("The iOS habits usage evidence counts")
struct MobileHabitEvidenceTests {
    @Test("a copy from Pesto counts as copied-then-left only when Pesto is left within a minute")
    func whenLeftSoonAfterCopy_thenCounted() {
        let copied = Date(timeIntervalSince1970: 1000)
        #expect(UsageEvidence.countsAsCopiedThenLeft(copiedAt: copied, leftAt: copied.addingTimeInterval(20)))
        #expect(UsageEvidence.countsAsCopiedThenLeft(copiedAt: copied, leftAt: copied.addingTimeInterval(60)))
        #expect(!UsageEvidence.countsAsCopiedThenLeft(copiedAt: copied, leftAt: copied.addingTimeInterval(61)))
        #expect(!UsageEvidence.countsAsCopiedThenLeft(copiedAt: copied, leftAt: copied.addingTimeInterval(-1)))
        #expect(!UsageEvidence.countsAsCopiedThenLeft(copiedAt: nil, leftAt: copied))
    }

    @Test("only the Paste button counts as adding a copy by hand")
    func whenAdded_thenOnlyPasteCounts() {
        #expect(UsageEvidence.kind(forAddedBy: .paste) == .copyAddedByHand)
        for method in CaptureMethod.allCases where method != .paste {
            #expect(UsageEvidence.kind(forAddedBy: method) == nil)
        }
    }
}
