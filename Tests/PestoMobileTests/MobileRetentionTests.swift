// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore
@testable import PestoMobile

@Suite("The Mac's Keep history for policy sweeps the iPhone and iPad history")
@MainActor
struct MobileRetentionTests {
    private let policy = RetentionPolicy.chosen(days: 30, maxItems: 5000)

    @Test("a timed clip is no longer offered by Shortcuts at its deadline and leaves the store")
    func whenTheClipDeadlineArrives_thenItCannotBeUsedAndIsRemoved() async throws {
        let time = TimeBox()
        let library = try await MobileTestLibrary(clock: { time.now })
        let added = try await library.add("This clip has a deadline")
        let item = try #require(library.store.item(for: added.id))
        library.state.setTimedExpiry(of: item, after: 3600)
        #expect(item.expiresAt == time.now + 3600)
        #expect(try library.state.shortcutClips(ids: [item.id]).map(\.id) == [item.id])
        let next = try await library.service.pruneTimedExpirations(at: time.now)
        #expect(next == time.now + 3600)

        time.advance(by: 3600)
        #expect(!library.state.canUseBeforeExpiry(item))
        #expect(try library.state.shortcutClips(ids: [item.id]).isEmpty)
        await library.state.waitForTimedExpirations()
        try await library.refreshed()
        #expect(library.store.item(for: added.id) == nil)
    }

    @Test("clearing a deadline leaves the clip available and is recorded for Undo")
    func whenAnExpiryIsCleared_thenTheClipStaysAvailable() async throws {
        let time = TimeBox()
        let library = try await MobileTestLibrary(clock: { time.now })
        let added = try await library.add("Keep this clip")
        let item = try #require(library.store.item(for: added.id))
        library.state.setTimedExpiry(of: item, after: 3600)
        let before = library.service.undoHistory.recordedCount
        library.state.setTimedExpiry(of: item, after: nil)
        #expect(item.expiresAt == nil)
        #expect(library.service.undoHistory.recordedCount == before + 1)
        time.advance(by: 7200)
        #expect(library.state.canUseBeforeExpiry(item))
    }

    @Test("a secret or sensitive clip takes an expiry, as on the Mac")
    func whenTheClipIsSecretOrSensitive_thenAnExpiryCanBeSet() async throws {
        let time = TimeBox()
        let library = try await MobileTestLibrary(clock: { time.now })
        let secret = try #require(try await library.store.item(for: library.add("hunter2-password").id))
        secret.sensitivityRaw = SensitivityCategory.password.rawValue
        let sensitive = try #require(try await library.store.item(for: library.add("a private note").id))
        library.state.toggleSensitive(sensitive)
        #expect(sensitive.isNSFW)

        for item in [secret, sensitive] {
            #expect(library.state.canSetTimedExpiry(of: item))
            library.state.setTimedExpiry(of: item, after: 3600)
            #expect(item.expiresAt == time.now + 3600)
        }
    }

    @Test("a Burn After Paste clip keeps its mark: iOS offers no way to set one back")
    func whenTheClipBurnsAfterPaste_thenItsExpiryIsNotChanged() async throws {
        let library = try await MobileTestLibrary()
        let item = try #require(try await library.store.item(for: library.add("burn me").id))
        item.expiresAt = .distantPast
        #expect(!library.state.canSetTimedExpiry(of: item))
        library.state.setTimedExpiry(of: item, after: 3600)
        #expect(item.expiresAt == .distantPast)
    }

    @Test("a sweep after the age limit removes unpinned clips and keeps pinned ones")
    func whenSweptAfterTheAgeLimit_thenOnlyPinnedClipsStay() async throws {
        let time = TimeBox()
        let library = try await MobileTestLibrary(clock: { time.now })
        library.state.retentionPolicy = { RetentionPolicy.chosen(days: 30, maxItems: 5000) }
        let old = try await library.add("an old clip")
        let kept = try await library.add("a pinned clip")
        _ = try await library.service.togglePinned(id: kept.id)
        try await library.refreshed()

        time.advance(by: 40 * 86_400)
        await library.state.pruneHistory(force: true)
        try await library.refreshed()

        #expect(library.store.item(for: old.id) == nil)
        #expect(library.store.item(for: kept.id) != nil)
    }

    @Test("forever keeps everything")
    func whenKeepingForever_thenNothingIsRemoved() async throws {
        let time = TimeBox()
        let library = try await MobileTestLibrary(clock: { time.now })
        library.state.retentionPolicy = { RetentionPolicy.chosen(days: RetentionChoices.foreverDays, maxItems: 5000) }
        let old = try await library.add("an old clip")

        time.advance(by: 400 * 86_400)
        await library.state.pruneHistory(force: true)
        try await library.refreshed()

        #expect(library.store.item(for: old.id) != nil)
    }

    @Test("a sweep runs at launch, then at most once an hour on coming back, and at once when the policy changes")
    func whenScheduled_thenTheTriggersAreDecided() {
        var schedule = RetentionSchedule()
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(schedule.shouldSweep(now: start, policy: policy, force: false))

        schedule.didSweep(at: start, policy: policy)
        #expect(!schedule.shouldSweep(now: start.addingTimeInterval(600), policy: policy, force: false))
        #expect(schedule.shouldSweep(now: start.addingTimeInterval(600), policy: policy, force: true))
        #expect(schedule.shouldSweep(now: start.addingTimeInterval(3601), policy: policy, force: false))
        let shorter = RetentionPolicy.chosen(days: 7, maxItems: 5000)
        #expect(schedule.shouldSweep(now: start.addingTimeInterval(60), policy: shorter, force: false))
    }

    @Test("coming back to the foreground twice in a row sweeps once")
    func whenForegroundedTwice_thenOneSweep() async throws {
        let time = TimeBox()
        let library = try await MobileTestLibrary(clock: { time.now })
        library.state.retentionPolicy = { RetentionPolicy.chosen(days: 30, maxItems: 5000) }
        await library.state.pruneHistory()
        let first = library.state.retentionSchedule.lastSweep
        time.advance(by: 60)
        await library.state.pruneHistory()

        #expect(first != nil)
        #expect(library.state.retentionSchedule.lastSweep == first)
    }

    @Test("lowering the limit counts the clips it would delete, not the ones the current limit already takes")
    func whenLowered_thenTheCountIsWhatTheChangeDeletes() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let day = 86_400.0
        let candidates = [
            (UUID(), now.addingTimeInterval(-200 * day), 10),
            (UUID(), now.addingTimeInterval(-60 * day), 10),
            (UUID(), now.addingTimeInterval(-10 * day), 10),
            (UUID(), now.addingTimeInterval(-1 * day), 10)
        ]
        let snapshot = RetentionSnapshot(candidates: candidates, expired: [])
        let year = RetentionPolicy.chosen(days: 365, maxItems: 5000)

        #expect(RetentionPreview.clipsLeaving(
            snapshot: snapshot, current: year, proposed: .chosen(days: 30, maxItems: 5000), now: now
        ) == 2)
        #expect(RetentionPreview.clipsLeaving(
            snapshot: snapshot, current: .chosen(days: 30, maxItems: 5000), proposed: .chosen(days: 7, maxItems: 5000),
            now: now
        ) == 1)
        #expect(RetentionPreview.clipsLeaving(
            snapshot: snapshot, current: year, proposed: .chosen(days: 365, maxItems: 5000), now: now
        ) == 0)
    }

    @Test("the app state counts what a shorter age limit would delete from the real history")
    func whenTheAgeIsShortened_thenTheHistoryIsCounted() async throws {
        let time = TimeBox()
        let library = try await MobileTestLibrary(clock: { time.now })
        library.state.retentionPolicy = { RetentionPolicy.chosen(days: 365, maxItems: 5000) }
        try await library.add("old one")
        try await library.add("old two")
        time.advance(by: 40 * 86_400)

        let shorter = await library.state.clipsLeaving(days: 30, maxItems: 5000)
        let longer = await library.state.clipsLeaving(days: 365, maxItems: 5000)
        #expect(shorter == 2)
        #expect(longer == 0)
    }

    @Test("the choices and the default are the Mac's")
    func whenChoices_thenTheMacs() {
        #expect(Setting.retentionDays.defaultValue == 30)
        #expect(Setting.retentionMaxItems.defaultValue == 5000)
        #expect(RetentionChoices.ageLabel(30) == "1 month")
        #expect(RetentionChoices.ageLabel(RetentionChoices.foreverDays) == "Forever")
    }

    @Test("a sweep and Clear History protect clips belonging to a collection even when not pinned")
    func whenInCollection_thenProtectedFromRetentionAndClearHistory() async throws {
        let time = TimeBox()
        let library = try await MobileTestLibrary(clock: { time.now })
        library.state.retentionPolicy = { RetentionPolicy.chosen(days: 30, maxItems: 5000) }
        let board = try #require(library.state.addCollection(named: "Work", existing: []))
        let loose = try await library.add("loose old clip")
        let kept = try await library.add("collection clip")
        library.state.moveToCollection(kept, collectionID: board.id)
        try await library.refreshed()

        time.advance(by: 40 * 86_400)
        await library.state.pruneHistory(force: true)
        try await library.refreshed()

        #expect(library.store.item(for: loose.id) == nil)
        #expect(library.store.item(for: kept.id) != nil)

        await library.state.clearHistory()
        try await library.refreshed()
        #expect(library.store.item(for: kept.id) != nil)
    }
}
