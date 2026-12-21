// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore

@Suite("Usage suggestions: from the person's own counts, about a setting, once ever")
struct UsageSuggestionPolicyTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func evidence(_ kind: UsageEvidence.Kind, count: Int, days: Int) -> UsageEvidence {
        var evidence = UsageEvidence()
        for index in 0..<count {
            let day = calendar.date(byAdding: .day, value: -(index % days), to: now) ?? now
            evidence.record(kind, at: day, calendar: calendar)
        }
        return evidence
    }

    private func next(
        _ facts: UsageSuggestionFacts,
        evidence: UsageEvidence = UsageEvidence(),
        ledger: SuggestionLedger = SuggestionLedger(serialized: ""),
        lastShown: Date? = nil
    )
    -> ShelfSuggestion? {
        UsageSuggestionPolicy.next(
            facts: facts, evidence: evidence, ledger: ledger, lastUsageShownAt: lastShown, now: now, calendar: calendar
        )
    }

    @Test("skipped copies are offered only on a Mac that never chose about them (set up before ADR 0012)")
    func whenRemoteCopiesNeverChosen_thenOffered() {
        var facts = UsageSuggestionFacts()
        facts.remoteCopiesNeverChosen = true
        let skipped = evidence(.remoteCopySkipped, count: 5, days: 2)
        #expect(next(facts, evidence: skipped) == .keepRemoteCopies(skipped: 5))

        facts.remoteCopiesNeverChosen = false
        #expect(next(facts, evidence: skipped) == nil, "a Mac that turned them off chose so; it is never asked")
    }

    @Test("links are offered previews only when the person never chose, at 5 links on 3 days")
    func whenLinkPreviewsNeverChosen_thenOffered() {
        var facts = UsageSuggestionFacts()
        facts.linkPreviewsNeverChosen = true
        facts.linksCopied = SetupFacts.Count(total: 5, days: 2)
        #expect(next(facts) == nil)
        facts.linksCopied = SetupFacts.Count(total: 7, days: 3)
        #expect(next(facts) == .loadLinkPreviews(links: 7))
    }

    @Test("the shelf shortcut is offered to someone who opens the shelf only from the menu bar")
    func whenMenuBarOnly_thenShortcutOffered() {
        var evidence = evidence(.shelfOpenedFromMenuBar, count: 6, days: 3)
        #expect(next(UsageSuggestionFacts(), evidence: evidence) == .shelfShortcut(menuBarOpens: 6))
        evidence.record(.shelfOpenedByShortcut, at: now, calendar: calendar)
        #expect(next(UsageSuggestionFacts(), evidence: evidence) == nil)
    }

    @Test("backup is offered at 10 pinned clips on a Mac with no backup")
    func whenManyPinnedAndNoBackup_thenBackupOffered() {
        var facts = UsageSuggestionFacts()
        facts.pinned = 9
        facts.backupIsSetUp = false
        #expect(next(facts) == nil)
        facts.pinned = 10
        #expect(next(facts) == .backUpPinned(clips: 10))
        facts.backupIsSetUp = true
        #expect(next(facts) == nil)
    }

    @Test("any answer is final: accepted or No Thanks, it is never offered again")
    func whenAnswered_thenNeverAgain() {
        var facts = UsageSuggestionFacts()
        facts.backupIsSetUp = false
        facts.pinned = 40
        for outcome in [SuggestionLedger.Outcome.accepted, .declined(atPasteCount: 0)] {
            var ledger = SuggestionLedger(serialized: "")
            let shown = ShelfSuggestion.backUpPinned(clips: 40)
            ledger.resolve(.backUpPinned, shown.ledgerID, as: outcome, now: now.addingTimeInterval(-90 * 86_400))
            #expect(next(facts, ledger: ledger) == nil)
        }
    }

    @Test("two usage suggestions are at least seven days apart")
    func whenOneWasShownRecently_thenWait() {
        var facts = UsageSuggestionFacts()
        facts.backupIsSetUp = false
        facts.pinned = 12
        #expect(next(facts, lastShown: now.addingTimeInterval(-6 * 86_400)) == nil)
        #expect(next(facts, lastShown: now.addingTimeInterval(-7 * 86_400)) != nil)
    }

    @Test("when several qualify, they come in a fixed order: copies, links, backup, then the shortcut tips")
    func whenSeveralQualify_thenFixedOrder() {
        var facts = UsageSuggestionFacts()
        facts.remoteCopiesNeverChosen = true
        facts.backupIsSetUp = false
        facts.pinned = 30
        let skipped = evidence(.remoteCopySkipped, count: 3, days: 2)
        #expect(next(facts, evidence: skipped)?.kind == .keepRemoteCopies)
        var ledger = SuggestionLedger(serialized: "")
        ledger.resolve(.keepRemoteCopies, ShelfSuggestion.keepRemoteCopies(skipped: 3).ledgerID, as: .accepted)
        #expect(next(facts, evidence: skipped, ledger: ledger)?.kind == .backUpPinned)
    }

    @Test("usage ledger ids are fixed per kind, and differ from every other kind")
    func whenLedgerIDsRead_thenStable() {
        let ids = [
            ShelfSuggestion.keepRemoteCopies(skipped: 1).ledgerID,
            ShelfSuggestion.keepRemoteCopies(skipped: 9).ledgerID,
            ShelfSuggestion.loadLinkPreviews(links: 1).ledgerID,
            ShelfSuggestion.shelfShortcut(menuBarOpens: 1).ledgerID,
            ShelfSuggestion.backUpPinned(clips: 1).ledgerID
        ]
        #expect(ids[0] == ids[1])
        #expect(Set(ids).count == 4)
        let all = ShelfSuggestionKind.allCases.filter(\.isUsage).map(ShelfSuggestion.usageLedgerID)
        #expect(Set(all).count == all.count, "every usage kind keeps its own pinned id")
        #expect(ShelfSuggestionKind.allCases.filter(\.isUsage)
            .allSatisfy { $0.scope == .system && !$0.countsTowardAutoDisable })
    }
}

@Suite("Shortcut tips: only for what the person does by hand, never once they use the faster way")
struct UsageShortcutTipTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private struct Habit {
        let kind: UsageEvidence.Kind
        let count: Int
        let days: Int

        init(_ kind: UsageEvidence.Kind, _ count: Int, _ days: Int) {
            self.kind = kind
            self.count = count
            self.days = days
        }
    }

    private func evidence(_ habits: [Habit]) -> UsageEvidence {
        var evidence = UsageEvidence()
        for habit in habits {
            for index in 0..<habit.count {
                let day = calendar.date(byAdding: .day, value: -(index % habit.days), to: now) ?? now
                evidence.record(habit.kind, at: day, calendar: calendar)
            }
        }
        return evidence
    }

    private func next(_ facts: UsageSuggestionFacts, _ evidence: UsageEvidence) -> ShelfSuggestion? {
        UsageSuggestionPolicy.next(
            facts: facts, evidence: evidence, ledger: SuggestionLedger(serialized: ""),
            lastUsageShownAt: nil, now: now, calendar: calendar
        )
    }

    @Test("pasting the clip before the last from the shelf on 3 days offers its shortcut, only while it has none")
    func whenPreviousClipFromShelf_thenShortcutOffered() {
        var facts = UsageSuggestionFacts()
        facts.previousClipShortcutSet = false
        let pastes = evidence([Habit(.previousClipShelfPaste, 5, 3)])
        #expect(next(facts, pastes) == .previousClipShortcut(pastes: 5))
        #expect(next(facts, evidence([Habit(.previousClipShelfPaste, 5, 2)])) == nil, "two days are not a habit")
        facts.previousClipShortcutSet = true
        #expect(next(facts, pastes) == nil)
    }

    @Test("plain-text pastes of the newest clip from the shelf offer the plain-text shortcut with its own keys")
    func whenPlainTextFromShelf_thenShortcutOffered() {
        var facts = UsageSuggestionFacts()
        facts.plainTextShortcutKeys = "⌃⌥⌘V"
        let pastes = evidence([Habit(.plainTextShelfPaste, 6, 3)])
        #expect(next(facts, pastes) == .plainTextShortcut(pastes: 6, keys: "⌃⌥⌘V"))
        #expect(next(facts, evidence([Habit(.plainTextShelfPaste, 6, 3), Habit(.plainTextShortcutPaste, 1, 1)])) == nil)
        facts.plainTextShortcutKeys = nil
        #expect(next(facts, pastes) == nil, "a shortcut the person turned off is never suggested")
    }

    @Test("runs of shelf pastes on 2 days suggest Paste One by One, never to someone who already uses it")
    func whenRunsOfShelfPastes_thenOneByOneSuggested() {
        #expect(next(UsageSuggestionFacts(), evidence([Habit(.shelfPasteRun, 3, 2)])) == .pasteOneByOne(runs: 3))
        #expect(next(UsageSuggestionFacts(), evidence([Habit(.shelfPasteRun, 3, 1)])) == nil)
        #expect(
            next(UsageSuggestionFacts(), evidence([Habit(.shelfPasteRun, 3, 2), Habit(.pasteOneByOneUsed, 1, 1)])) ==
                nil
        )
    }
}

@Suite("A run of shelf pastes")
struct ShelfPasteRunTests {
    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    @Test("three pastes, each within 90 seconds of the last, make one run, counted once")
    func whenThreeQuickPastes_thenOneRun() {
        var run = ShelfPasteRun()
        let answers = [0, 30, 100, 150, 200].map { run.notePaste(at: start.addingTimeInterval(TimeInterval($0))) }
        #expect(answers == [false, false, true, false, false])
    }

    @Test("a pause longer than 90 seconds starts over")
    func whenPause_thenStartsOver() {
        var run = ShelfPasteRun()
        let answers = [0, 60, 151, 200, 260].map { run.notePaste(at: start.addingTimeInterval(TimeInterval($0))) }
        #expect(answers == [false, false, false, false, true])
    }

    @Test("a clock that moves back starts over instead of counting")
    func whenClockMovesBack_thenStartsOver() {
        var run = ShelfPasteRun()
        let answers = [100, 50, 60].map { run.notePaste(at: start.addingTimeInterval(TimeInterval($0))) }
        #expect(answers == [false, false, false])
    }
}

@Suite("Usage suggestions on the shelf follow the shelf's own rules")
struct UsageSuggestionShelfTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private var backupInput: UsageSuggestionInput {
        var facts = UsageSuggestionFacts()
        facts.backupIsSetUp = false
        facts.pinned = 20
        return UsageSuggestionInput(facts: facts, evidence: UsageEvidence(), lastShownAt: nil)
    }

    private func context(_ change: (inout ShelfSuggestionContext) -> Void = { _ in }) -> ShelfSuggestionContext {
        var context = ShelfSuggestionContext(
            now: now, armedAt: now.addingTimeInterval(-30 * 86_400), fastSuggestions: false, usage: backupInput
        )
        change(&context)
        return context
    }

    private func next(_ context: ShelfSuggestionContext) -> ShelfSuggestion? {
        ShelfSuggestionPolicy.next(
            context: context, facts: ShelfSuggestionFacts(clips: [], assignedSlots: [], unavailableSlots: []),
            ledger: SuggestionLedger(serialized: "")
        )
    }

    @Test("with nothing about clips to say, the shelf offers the usage suggestion")
    func whenNoClipSuggestion_thenUsage() {
        #expect(next(context()) == .backUpPinned(clips: 20))
    }

    @Test("usage suggestions need no Accessibility or live hotkeys, unlike the shortcut offers")
    func whenNoAccessibility_thenUsageStillOffered() {
        #expect(next(context { $0.hasAccessibility = false
            $0.hotkeysLive = false
        }) == .backUpPinned(clips: 20))
    }

    @Test("the switch, the lock, a cover, setup's quiet days and the daily cooldown silence them too")
    func whenSuppressed_thenNothing() {
        #expect(next(context { $0.isEnabled = false }) == nil)
        #expect(next(context { $0.isHistoryLocked = true }) == nil)
        #expect(next(context { $0.isContentCovered = true }) == nil)
        #expect(next(context { $0.armedAt = now.addingTimeInterval(-86_400) }) == nil)
        #expect(next(context { $0.lastShownAt = now.addingTimeInterval(-3600) }) == nil)
    }

    @Test("backUpPinned banner copy says saved clips because it counts collections and snippets too")
    func whenBackUpPinnedTitleRequested_thenUsesSavedClips() {
        let title = ShelfSuggestionCopy.usageTitle(.backUpPinned(clips: 20)) ?? ""
        #expect(title.contains("20 saved clips"))
        #expect(!title.contains("pinned clips"))
        #expect(SuggestionStats.name(of: .backUpPinned) == "Backing up saved clips")
    }
}

@Suite("Which Macs never chose about copies from other devices and link previews (ADR 0012)")
struct UsageSuggestionNeverChosenTests {
    @Test("a Mac set up before ADR 0012 that never touched the switches has never chosen")
    func whenSetUpBefore0042_thenNeverChosen() {
        let defaults = ThrowawayDefaults.make()
        defaults.set(true, for: Setting.hasOnboarded)
        OnboardingDefaults.applyOnce(defaults: defaults, isLive: true)
        #expect(UsageSuggestionFacts.isNeverChosen(Setting.keepsRemoteCopies, in: defaults))
        #expect(UsageSuggestionFacts.isNeverChosen(Setting.linkPreviews, in: defaults))
    }

    @Test("a new Mac got them on at setup, so it is never asked")
    func whenNewMac_thenChosen() {
        let defaults = ThrowawayDefaults.make()
        OnboardingDefaults.applyOnce(defaults: defaults, isLive: true)
        #expect(!UsageSuggestionFacts.isNeverChosen(Setting.keepsRemoteCopies, in: defaults))
        #expect(!UsageSuggestionFacts.isNeverChosen(Setting.linkPreviews, in: defaults))
    }

    @Test("a person who turned one off chose so, and is never asked")
    func whenTurnedOff_thenChosen() {
        let defaults = ThrowawayDefaults.make()
        defaults.set(true, for: Setting.hasOnboarded)
        defaults.set(false, for: Setting.linkPreviews)
        #expect(!UsageSuggestionFacts.isNeverChosen(Setting.linkPreviews, in: defaults))
    }
}
