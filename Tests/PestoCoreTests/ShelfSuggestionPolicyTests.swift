// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore

@Suite("Shelf suggestion policy")
struct ShelfSuggestionPolicyTests {
    private let calendar = Calendar.current
    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    private func context(
        isEnabled: Bool = true,
        hasOnboarded: Bool = true,
        armedDaysAgo: Int = 10,
        lastShownHoursAgo: Int? = 30,
        hotkeysLive: Bool = true,
        hasAccessibility: Bool = true,
        isHistoryLocked: Bool = false,
        isContentCovered: Bool = false,
        isStackActive: Bool = false,
        isSearching: Bool = false,
        otherBannerVisible: Bool = false,
        fastSuggestions: Bool = false,
        focusedClipID: UUID? = nil
    )
    -> ShelfSuggestionContext {
        let armedAt = calendar.date(byAdding: .day, value: -armedDaysAgo, to: now)
        let lastShownAt = lastShownHoursAgo.flatMap { calendar.date(byAdding: .hour, value: -$0, to: now) }
        return ShelfSuggestionContext(
            now: now,
            isEnabled: isEnabled,
            hasOnboarded: hasOnboarded,
            armedAt: armedAt,
            lastShownAt: lastShownAt,
            hotkeysLive: hotkeysLive,
            hasAccessibility: hasAccessibility,
            isHistoryLocked: isHistoryLocked,
            isContentCovered: isContentCovered,
            isStackActive: isStackActive,
            isSearching: isSearching,
            otherBannerVisible: otherBannerVisible,
            fastSuggestions: fastSuggestions,
            focusedClipID: focusedClipID
        )
    }

    private func makeClip(
        id: UUID = UUID(),
        pasteCount: Int = 6,
        daysAgoUsed: Int = 1,
        isPinned: Bool = false,
        shortcutSlot: Int? = nil,
        shortcutLastUsedDaysAgo: Int? = nil,
        kind: ClipboardType = .text,
        textLength: Int = 100,
        isSensitive: Bool = false,
        isNSFW: Bool = false,
        analysisPending: Bool = false,
        expires: Bool = false,
        shelfPastesThisRun: Int = 1,
        pasteDays: Int = 3,
        familySize: Int = 1,
        familyDays: Int = 1,
        representative: UUID? = nil
    )
    -> ShelfClipFacts {
        let lastUsedAt = calendar.date(byAdding: .day, value: -daysAgoUsed, to: now) ?? now
        let shortcutLastUsedAt = shortcutLastUsedDaysAgo.flatMap { calendar.date(byAdding: .day, value: -$0, to: now) }
        return ShelfClipFacts(
            id: id,
            pasteCount: pasteCount,
            lastUsedAt: lastUsedAt,
            isPinned: isPinned,
            shortcutSlot: shortcutSlot,
            shortcutLastUsedAt: shortcutLastUsedAt,
            kind: kind,
            textLength: textLength,
            isSensitive: isSensitive,
            isNSFW: isNSFW,
            analysisPending: analysisPending,
            expires: expires,
            shelfPastesThisRun: shelfPastesThisRun,
            pasteDaysInWindow: pasteDays,
            familySize: familySize,
            familyDays: familyDays,
            familyRepresentative: representative
        )
    }

    @Test("a clip pasted on three different days with a shelf paste this run is offered the lowest free shortcut")
    func whenClipPastedOnThreeDays_thenOffersLowestFreeShortcut() {
        let clip = makeClip(pasteCount: 6, daysAgoUsed: 2, shelfPastesThisRun: 1)
        let facts = ShelfSuggestionFacts(clips: [clip], assignedSlots: [], unavailableSlots: [])
        let result = ShelfSuggestionPolicy.next(
            context: context(),
            facts: facts,
            ledger: SuggestionLedger(serialized: "")
        )

        #expect(result == .shortcutOffer(clip: clip.id, slot: 1, pasteCount: 6, isPinned: false))
    }

    @Test("two days is not a habit, and a paste only elsewhere than the shelf this run is not offered")
    func whenUnderThreshold_thenNoOffer() {
        let twoDays = makeClip(pasteCount: 9, pasteDays: 2)
        let facts1 = ShelfSuggestionFacts(clips: [twoDays], assignedSlots: [], unavailableSlots: [])
        #expect(ShelfSuggestionPolicy
            .next(context: context(), facts: facts1, ledger: SuggestionLedger(serialized: "")) == nil)

        let noShelfPasteThisRun = makeClip(pasteCount: 6, daysAgoUsed: 2, shelfPastesThisRun: 0)
        let facts3 = ShelfSuggestionFacts(clips: [noShelfPasteThisRun], assignedSlots: [], unavailableSlots: [])
        #expect(ShelfSuggestionPolicy
            .next(context: context(), facts: facts3, ledger: SuggestionLedger(serialized: "")) == nil)
    }

    @Test("lowest slot assigned or unavailable skips to next free")
    func whenLowestNumbersAssignedOrUnavailable_thenOffersNextFree() {
        let clip = makeClip(pasteCount: 6)
        let facts = ShelfSuggestionFacts(clips: [clip], assignedSlots: [1, 2], unavailableSlots: [3])
        let result = ShelfSuggestionPolicy.next(
            context: context(),
            facts: facts,
            ledger: SuggestionLedger(serialized: "")
        )
        #expect(result == .shortcutOffer(clip: clip.id, slot: 4, pasteCount: 6, isPinned: false))
    }

    @Test("when all slots 1 to 9 taken, no offer")
    func whenAllNineAssignedOrUnavailable_thenNoOffer() {
        let clip = makeClip(pasteCount: 6)
        let facts = ShelfSuggestionFacts(clips: [clip], assignedSlots: Set(1...9), unavailableSlots: [])
        #expect(ShelfSuggestionPolicy
            .next(context: context(), facts: facts, ledger: SuggestionLedger(serialized: "")) == nil)
    }

    @Test("when sensitive or credential or hidden, never suggested for any kind")
    func whenClipIsSensitive_thenNeverSuggested() {
        let clip = makeClip(pasteCount: 10, isSensitive: true)
        let facts = ShelfSuggestionFacts(clips: [clip], assignedSlots: [], unavailableSlots: [])
        #expect(ShelfSuggestionPolicy
            .next(context: context(), facts: facts, ledger: SuggestionLedger(serialized: "")) == nil)
    }

    @Test("when NSFW, analysis pending, or expiring, not suggested")
    func whenClipIsNSFWOrPendingOrExpiring_thenNotSuggested() {
        let nsfw = makeClip(isNSFW: true)
        let pending = makeClip(analysisPending: true)
        let expiring = makeClip(expires: true)
        for c in [nsfw, pending, expiring] {
            let facts = ShelfSuggestionFacts(clips: [c], assignedSlots: [], unavailableSlots: [])
            #expect(ShelfSuggestionPolicy.next(
                context: context(),
                facts: facts,
                ledger: SuggestionLedger(serialized: "")
            ) == nil)
        }
    }

    @Test("text length filtering respects 1...20000; legacy 0 is eligible; image skips length check")
    func whenTextLengthChecked_thenMatchesRules() {
        let tooLong = makeClip(textLength: 20_001)
        #expect(!ShelfSuggestionPolicy.isEligibleForShortcut(tooLong))

        let legacyZero = makeClip(textLength: 0)
        #expect(ShelfSuggestionPolicy.isEligibleForShortcut(legacyZero))

        let image = makeClip(kind: .image, textLength: 0)
        #expect(ShelfSuggestionPolicy.isEligibleForShortcut(image))
    }

    @Test("when already has shortcut, no shortcut offer")
    func whenAlreadyHasShortcut_thenNoShortcutOffer() {
        let clip = makeClip(shortcutSlot: 1)
        let facts = ShelfSuggestionFacts(clips: [clip], assignedSlots: [1], unavailableSlots: [])
        let res = ShelfSuggestionPolicy.next(context: context(), facts: facts, ledger: SuggestionLedger(serialized: ""))
        if case .shortcutOffer = res {
            Issue.record("Expected no shortcut offer for clip with shortcut")
        }
    }

    @Test("when fastSuggestions flag is set, quiet period after arming and 3-day habit requirement are bypassed")
    func whenFastSuggestions_thenBypassesArmingQuietDaysAndRequiresOneDayHabit() {
        // 1. Arming quiet period bypassed: armed 1 day ago (< 3 days), standard suppresses, fastSuggestions passes
        let clip = makeClip(pasteCount: 6, shelfPastesThisRun: 1, pasteDays: 3)
        let facts = ShelfSuggestionFacts(clips: [clip], assignedSlots: [], unavailableSlots: [])
        let ledger = SuggestionLedger(serialized: "")
        let standardContext = context(armedDaysAgo: 1, fastSuggestions: false)
        let fastContext = context(armedDaysAgo: 1, fastSuggestions: true)

        #expect(ShelfSuggestionPolicy.isSuppressed(standardContext))
        #expect(!ShelfSuggestionPolicy.isSuppressed(fastContext))
        #expect(ShelfSuggestionPolicy.next(context: standardContext, facts: facts, ledger: ledger) == nil)
        #expect(ShelfSuggestionPolicy.next(context: fastContext, facts: facts, ledger: ledger) != nil)

        // 2. Habit requirement reduced to 1 day: pasteDays = 1, standard gives nil, fastSuggestions offers shortcut
        let oneDayClip = makeClip(pasteCount: 6, shelfPastesThisRun: 1, pasteDays: 1)
        let oneDayFacts = ShelfSuggestionFacts(clips: [oneDayClip], assignedSlots: [], unavailableSlots: [])
        let armedFastContext = context(armedDaysAgo: 10, fastSuggestions: true)
        let armedStandardContext = context(armedDaysAgo: 10, fastSuggestions: false)

        #expect(ShelfSuggestionPolicy.next(context: armedStandardContext, facts: oneDayFacts, ledger: ledger) == nil)
        #expect(ShelfSuggestionPolicy
            .next(context: armedFastContext, facts: oneDayFacts, ledger: ledger) == .shortcutOffer(
                clip: oneDayClip.id,
                slot: 1,
                pasteCount: 6,
                isPinned: false
            ))

        // 3. Accessibility / lock suppression still respected under fastSuggestions
        #expect(ShelfSuggestionPolicy.isSuppressed(context(hasAccessibility: false, fastSuggestions: true)))
        #expect(ShelfSuggestionPolicy.isSuppressed(context(isHistoryLocked: true, fastSuggestions: true)))
    }

    @Test("suppression rules: disabled, not onboarded, un-armed, arming quiet period, cooldown")
    func whenContextSuppressed_thenNil() {
        let clip = makeClip()
        let facts = ShelfSuggestionFacts(clips: [clip], assignedSlots: [], unavailableSlots: [])
        let ledger = SuggestionLedger(serialized: "")

        #expect(ShelfSuggestionPolicy.next(context: context(isEnabled: false), facts: facts, ledger: ledger) == nil)
        #expect(ShelfSuggestionPolicy.next(context: context(hasOnboarded: false), facts: facts, ledger: ledger) == nil)
        #expect(ShelfSuggestionPolicy
            .next(context: context(armedDaysAgo: 1), facts: facts, ledger: ledger) == nil) // quiet period < 3 days
        #expect(ShelfSuggestionPolicy
            .next(context: context(lastShownHoursAgo: 12), facts: facts, ledger: ledger) == nil) // cooldown < 24h
        #expect(ShelfSuggestionPolicy.next(context: context(hotkeysLive: false), facts: facts, ledger: ledger) == nil)
        #expect(ShelfSuggestionPolicy
            .next(context: context(hasAccessibility: false), facts: facts, ledger: ledger) == nil)
        #expect(ShelfSuggestionPolicy
            .next(context: context(isHistoryLocked: true), facts: facts, ledger: ledger) == nil)
        #expect(ShelfSuggestionPolicy
            .next(context: context(isContentCovered: true), facts: facts, ledger: ledger) == nil)
        #expect(ShelfSuggestionPolicy.next(context: context(isStackActive: true), facts: facts, ledger: ledger) == nil)
        #expect(ShelfSuggestionPolicy.next(context: context(isSearching: true), facts: facts, ledger: ledger) == nil)
        #expect(ShelfSuggestionPolicy
            .next(context: context(otherBannerVisible: true), facts: facts, ledger: ledger) == nil)
    }

    @Test("shortcut offer beats reminder beats release beats snippet")
    func whenSeveralKindsEligible_thenPriorityOrderHolds() {
        let offerClip = makeClip(id: UUID(), pasteCount: 6, shelfPastesThisRun: 1)
        let reminderClip = makeClip(
            id: UUID(),
            isPinned: true,
            shortcutSlot: 1,
            shortcutLastUsedDaysAgo: 20,
            shelfPastesThisRun: 5
        )
        let facts = ShelfSuggestionFacts(clips: [reminderClip, offerClip], assignedSlots: [1], unavailableSlots: [])
        let res = ShelfSuggestionPolicy.next(context: context(), facts: facts, ledger: SuggestionLedger(serialized: ""))
        #expect(res == .shortcutOffer(clip: offerClip.id, slot: 2, pasteCount: 6, isPinned: false))
    }

    @Test("dormant release suggested when shortcut idle 60 days and not used lately")
    func whenShortcutIdleSixtyDays_thenReleaseSuggested() {
        let clip = makeClip(
            daysAgoUsed: 20,
            isPinned: true,
            shortcutSlot: 4,
            shortcutLastUsedDaysAgo: 60,
            shelfPastesThisRun: 0
        )
        let facts = ShelfSuggestionFacts(clips: [clip], assignedSlots: [4], unavailableSlots: [])
        let res = ShelfSuggestionPolicy.next(
            context: context(armedDaysAgo: 70),
            facts: facts,
            ledger: SuggestionLedger(serialized: "")
        )
        #expect(res == .shortcutRelease(clip: clip.id, slot: 4, idleWeeks: 8))
    }

    @Test("when shortcut used never and armed recently, grace period blocks release")
    func whenShortcutUsedNever_andArmedRecently_thenGraceBlocksRelease() {
        let clip = makeClip(
            daysAgoUsed: 20,
            isPinned: true,
            shortcutSlot: 4,
            shortcutLastUsedDaysAgo: nil,
            shelfPastesThisRun: 0
        )
        // Armed only 30 days ago (< 60 days)
        let facts = ShelfSuggestionFacts(clips: [clip], assignedSlots: [4], unavailableSlots: [])
        let res = ShelfSuggestionPolicy.next(
            context: context(armedDaysAgo: 30),
            facts: facts,
            ledger: SuggestionLedger(serialized: "")
        )
        #expect(res == nil)
    }

    @Test("shortcut reminder offered after 5 shelf pastes this run and shortcut unused 14 days")
    func whenShelfPastedFiveTimesAndShortcutUnusedTwoWeeks_thenReminder() {
        let clip = makeClip(
            daysAgoUsed: 0,
            isPinned: true,
            shortcutSlot: 3,
            shortcutLastUsedDaysAgo: 15,
            shelfPastesThisRun: 5
        )
        let facts = ShelfSuggestionFacts(clips: [clip], assignedSlots: [3], unavailableSlots: [])
        let res = ShelfSuggestionPolicy.next(context: context(), facts: facts, ledger: SuggestionLedger(serialized: ""))
        #expect(res == .shortcutReminder(clip: clip.id, slot: 3))
    }

    @Test("a family of look-alikes from two days is a snippet suggestion, standing for its representative")
    func whenFamilyOfThreeOnTwoDays_thenSnippetSuggested() {
        let representative = UUID()
        let clip = makeClip(pasteDays: 0, familySize: 3, familyDays: 2, representative: representative)
        let facts = ShelfSuggestionFacts(clips: [clip], assignedSlots: [], unavailableSlots: [])

        let res = ShelfSuggestionPolicy.next(context: context(), facts: facts, ledger: SuggestionLedger(serialized: ""))

        #expect(res == .snippet(clip: representative, familySize: 3))
    }

    @Test("two look-alikes, one day, no paste from the shelf or an answered family are not suggested")
    func whenFamilyTooSmallOrAnswered_thenNothing() {
        let representative = UUID()
        var ledger = SuggestionLedger(serialized: "")
        ledger.resolve(.snippet, representative, as: .declined(atPasteCount: 1))
        let cases: [(ShelfClipFacts, SuggestionLedger)] = [
            (
                makeClip(pasteDays: 0, familySize: 2, familyDays: 2, representative: representative),
                SuggestionLedger(serialized: "")
            ),
            (
                makeClip(pasteDays: 0, familySize: 4, familyDays: 1, representative: representative),
                SuggestionLedger(serialized: "")
            ),
            (
                makeClip(
                    shelfPastesThisRun: 0,
                    pasteDays: 0,
                    familySize: 4,
                    familyDays: 3,
                    representative: representative
                ),
                SuggestionLedger(serialized: "")
            ),
            (makeClip(pasteDays: 0, familySize: 4, familyDays: 3, representative: representative), ledger)
        ]
        for (clip, ledger) in cases {
            let facts = ShelfSuggestionFacts(clips: [clip], assignedSlots: [], unavailableSlots: [])
            #expect(ShelfSuggestionPolicy.next(context: context(), facts: facts, ledger: ledger) == nil)
        }
    }

    @Test("text that repeats exactly gets a shortcut, never a snippet")
    func whenExactRepeatWithNoFreeSlot_thenNoSnippet() {
        let clip = makeClip(pasteCount: 30, pasteDays: 9)
        let facts = ShelfSuggestionFacts(clips: [clip], assignedSlots: Set(1...9), unavailableSlots: [])

        #expect(ShelfSuggestionPolicy
            .next(context: context(), facts: facts, ledger: SuggestionLedger(serialized: "")) == nil)
    }

    @Test("a declined offer stays away with the pause over, and returns once, after doubled pastes and thirty days")
    func whenDeclined_thenOfferReturnsOnlyAfterDoubledPastesAndThirtyDays() {
        let id = UUID()
        var ledger = SuggestionLedger(serialized: "")
        let declinedOn = now.addingTimeInterval(-31 * 86_400)
        ledger.resolve(.shortcutOffer, id, as: .declined(atPasteCount: 7), now: declinedOn)

        func offer(pastes: Int) -> ShelfSuggestion? {
            let facts = ShelfSuggestionFacts(
                clips: [makeClip(id: id, pasteCount: pastes)],
                assignedSlots: [],
                unavailableSlots: []
            )
            return ShelfSuggestionPolicy.next(context: context(lastShownHoursAgo: 30), facts: facts, ledger: ledger)
        }

        #expect(offer(pastes: 13)?.kind != .shortcutOffer)
        #expect(offer(pastes: 14)?.kind == .shortcutOffer)
    }

    @Test("when focused clip is eligible for a shortcut offer, it beats a higher-paste unfocused clip")
    func whenFocusedClipEligible_thenPrioritizedForOffer() {
        let higherUnfocused = makeClip(pasteCount: 20, shelfPastesThisRun: 1)
        let focusedEligible = makeClip(pasteCount: 4, shelfPastesThisRun: 1)
        let facts = ShelfSuggestionFacts(
            clips: [higherUnfocused, focusedEligible],
            assignedSlots: [],
            unavailableSlots: []
        )

        let res = ShelfSuggestionPolicy.next(
            context: context(focusedClipID: focusedEligible.id),
            facts: facts,
            ledger: SuggestionLedger(serialized: "")
        )

        #expect(res == .shortcutOffer(clip: focusedEligible.id, slot: 1, pasteCount: 4, isPinned: false))
    }

    @Test("post-quantum sync upgrade suggestion fires when epoch is ready, even without Accessibility")
    func whenSyncPQReadyWithoutAccessibility_thenSuggestsSyncUpgrade() {
        var ctx = context(hotkeysLive: false, hasAccessibility: false)
        ctx.syncPostQuantumReadyEpoch = 1
        let facts = ShelfSuggestionFacts(clips: [], assignedSlots: [], unavailableSlots: [])

        let res = ShelfSuggestionPolicy.next(context: ctx, facts: facts, ledger: SuggestionLedger(serialized: ""))
        #expect(res == .syncPostQuantumUpgrade(epoch: 1))
        #expect(res?.clipID == nil)
        #expect(ShelfSuggestionKind.syncPostQuantumUpgrade.scope == .system)
        #expect(!ShelfSuggestionKind.syncPostQuantumUpgrade.countsTowardAutoDisable)
        #expect(ShelfSuggestionKind.syncPostQuantumUpgrade.isTemporary)
    }

    @Test("post-quantum sync upgrade suggestion is suppressed when locked, covered, searching, or disabled")
    func whenSyncPQSuppressed_thenNil() {
        let facts = ShelfSuggestionFacts(clips: [], assignedSlots: [], unavailableSlots: [])
        let ledger = SuggestionLedger(serialized: "")

        for flag in ["locked", "covered", "searching", "disabled", "banner"] {
            var ctx = context()
            ctx.syncPostQuantumReadyEpoch = 1
            switch flag {
            case "locked": ctx.isHistoryLocked = true
            case "covered": ctx.isContentCovered = true
            case "searching": ctx.isSearching = true
            case "disabled": ctx.isEnabled = false
            case "banner": ctx.otherBannerVisible = true
            default: break
            }
            #expect(ShelfSuggestionPolicy.next(context: ctx, facts: facts, ledger: ledger) == nil)
        }
    }

    @Test("when post-quantum sync suggestion is blocked, policy falls through to shortcut offer")
    func whenSyncPQBlocked_thenFallsThroughToShortcutOffer() {
        var ctx = context()
        ctx.syncPostQuantumReadyEpoch = 1
        let clip = makeClip(pasteCount: 6, shelfPastesThisRun: 1)
        let facts = ShelfSuggestionFacts(clips: [clip], assignedSlots: [], unavailableSlots: [])

        var ledger = SuggestionLedger(serialized: "")
        ledger.resolve(
            .syncPostQuantumUpgrade,
            ShelfSuggestion.syncPostQuantumUpgrade(epoch: 1).ledgerID,
            as: .declined(atPasteCount: 0),
            now: now
        )

        let res = ShelfSuggestionPolicy.next(context: ctx, facts: facts, ledger: ledger)
        #expect(res == .shortcutOffer(clip: clip.id, slot: 1, pasteCount: 6, isPinned: false))
    }
}

extension ShelfSuggestionPolicyTests {
    @Test("snippet suggestions fire even without Accessibility or live global hotkeys")
    func whenNoAccessibilityOrHotkeys_thenSnippetStillSuggested() {
        let representative = UUID()
        let clip = makeClip(pasteDays: 0, familySize: 3, familyDays: 2, representative: representative)
        let facts = ShelfSuggestionFacts(clips: [clip], assignedSlots: [], unavailableSlots: [])
        let ctx = context(hotkeysLive: false, hasAccessibility: false)

        let res = ShelfSuggestionPolicy.next(context: ctx, facts: facts, ledger: SuggestionLedger(serialized: ""))
        #expect(res == .snippet(clip: representative, familySize: 3))
    }
}
