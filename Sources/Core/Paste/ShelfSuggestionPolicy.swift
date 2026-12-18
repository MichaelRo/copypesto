// SPDX-License-Identifier: MIT
import Foundation

public enum ShelfSuggestionPolicy {
    public enum Thresholds {
        public static let habitMinimumDays = 3
        public static let familyMinimumSize = 3
        public static let familyMinimumDays = 2
        public static let offerTextLengths = 1...20_000
        public static let quietDaysAfterArming = 3
        public static let minimumHoursBetween = 24
        public static let releaseIdleDays = 60
        public static let releaseRecentUseDays = 14
        public static let reminderShelfPastes = 5
        public static let reminderQuietDays = 14
        public static let declinesBeforeOff = 4
        public static let ignoredShowsBeforeMute = 3
    }

    public static func isBaseSuppressed(_ context: ShelfSuggestionContext) -> Bool {
        guard context.isEnabled,
              context.hasOnboarded,
              let armedAt = context.armedAt,
              !context.isHistoryLocked,
              !context.isContentCovered,
              !context.isStackActive,
              !context.isSearching,
              !context.otherBannerVisible else { return true }

        let calendar = Calendar.current
        if !context.fastSuggestions,
           let quietEnd = calendar.date(byAdding: .day, value: Thresholds.quietDaysAfterArming, to: armedAt),
           context.now < quietEnd
        {
            return true
        }

        if let lastShown = context.lastShownAt,
           let cooldownEnd = calendar.date(byAdding: .hour, value: Thresholds.minimumHoursBetween, to: lastShown),
           context.now < cooldownEnd
        {
            return true
        }

        return false
    }

    public static func isSuppressed(_ context: ShelfSuggestionContext) -> Bool {
        isBaseSuppressed(context) || !context.hotkeysLive || !context.hasAccessibility
    }

    public static func freeSlot(assigned: Set<Int>, unavailable: Set<Int>) -> Int? {
        (1...9).first { !assigned.contains($0) && !unavailable.contains($0) }
    }

    public static func isEligibleForShortcut(_ clip: ShelfClipFacts) -> Bool {
        guard !clip.isSensitive,
              !clip.isNSFW,
              !clip.analysisPending,
              !clip.expires else { return false }

        if clip.kind == .text || clip.kind == .code || clip.kind == .url {
            if clip.textLength != 0, !Thresholds.offerTextLengths.contains(clip.textLength) {
                return false
            }
        }
        return true
    }

    public static func next(
        context: ShelfSuggestionContext,
        facts: ShelfSuggestionFacts,
        ledger: SuggestionLedger
    )
    -> ShelfSuggestion? {
        if isBaseSuppressed(context) { return nil }

        if let epoch = context.syncPostQuantumReadyEpoch {
            let candidate = ShelfSuggestion.syncPostQuantumUpgrade(epoch: epoch)
            if !ledger.isBlocked(.syncPostQuantumUpgrade, candidate.ledgerID, pastes: 0, now: context.now) {
                return candidate
            }
        }

        if let clipSuggestion = nextClipSuggestion(context: context, facts: facts, ledger: ledger) {
            return clipSuggestion
        }
        guard let usage = context.usage else { return nil }
        return UsageSuggestionPolicy.next(
            facts: usage.facts, evidence: usage.evidence, ledger: ledger,
            lastUsageShownAt: usage.lastShownAt, now: context.now
        )
    }

    private static func nextClipSuggestion(
        context: ShelfSuggestionContext,
        facts: ShelfSuggestionFacts,
        ledger: SuggestionLedger
    )
    -> ShelfSuggestion? {
        let calendar = Calendar.current
        let eligible = facts.clips.filter { clip in
            isEligibleForShortcut(clip)
        }

        if context.hotkeysLive, context.hasAccessibility {
            if let suggestion = nextShortcutOffer(
                eligible: eligible,
                facts: facts,
                context: context,
                ledger: ledger,
                calendar: calendar
            ) {
                return suggestion
            }

            if let suggestion = nextShortcutReminder(
                eligible: eligible,
                context: context,
                ledger: ledger,
                calendar: calendar
            ) {
                return suggestion
            }

            if let suggestion = nextShortcutRelease(
                eligible: eligible,
                context: context,
                ledger: ledger,
                calendar: calendar
            ) {
                return suggestion
            }
        }

        return nextSnippet(
            eligible: eligible,
            context: context,
            ledger: ledger,
            calendar: calendar
        )
    }

    private static func nextShortcutOffer(
        eligible: [ShelfClipFacts],
        facts: ShelfSuggestionFacts,
        context: ShelfSuggestionContext,
        ledger: SuggestionLedger,
        calendar _: Calendar
    )
    -> ShelfSuggestion? {
        guard let slot = freeSlot(assigned: facts.assignedSlots, unavailable: facts.unavailableSlots) else {
            return nil
        }
        let requiredHabitDays = context.fastSuggestions ? 1 : Thresholds.habitMinimumDays
        let candidates = eligible.filter { clip in
            clip.shortcutSlot == nil
                && clip.pasteDaysInWindow >= requiredHabitDays
                && clip.shelfPastesThisRun >= 1
                && !ledger.isBlocked(.shortcutOffer, clip.id, pastes: clip.pasteCount, now: context.now)
        }.sorted {
            if $0.pasteCount != $1.pasteCount { return $0.pasteCount > $1.pasteCount }
            if $0.lastUsedAt != $1.lastUsedAt { return $0.lastUsedAt > $1.lastUsedAt }
            return $0.id.uuidString < $1.id.uuidString
        }

        guard let best = (context.focusedClipID.flatMap { focused in
            candidates.first { $0.id == focused }
        }) ?? candidates.first else { return nil }
        return .shortcutOffer(clip: best.id, slot: slot, pasteCount: best.pasteCount, isPinned: best.isPinned)
    }

    private static func nextShortcutReminder(
        eligible: [ShelfClipFacts],
        context: ShelfSuggestionContext,
        ledger: SuggestionLedger,
        calendar: Calendar
    )
    -> ShelfSuggestion? {
        let cutoff = calendar.date(
            byAdding: .day,
            value: -Thresholds.reminderQuietDays,
            to: context.now
        ) ?? .distantPast
        let candidates = eligible.filter { clip in
            guard clip.shortcutSlot != nil else { return false }
            let idleEnough = clip.shortcutLastUsedAt == nil || (clip.shortcutLastUsedAt ?? .distantFuture) <= cutoff
            return clip.shelfPastesThisRun >= Thresholds.reminderShelfPastes
                && idleEnough
                && !ledger.isBlocked(.shortcutReminder, clip.id, pastes: clip.pasteCount, now: context.now)
        }.sorted {
            if $0.shelfPastesThisRun != $1.shelfPastesThisRun { return $0.shelfPastesThisRun > $1.shelfPastesThisRun }
            if $0.lastUsedAt != $1.lastUsedAt { return $0.lastUsedAt > $1.lastUsedAt }
            return $0.id.uuidString < $1.id.uuidString
        }

        guard let best = candidates.first, let slot = best.shortcutSlot else { return nil }
        return .shortcutReminder(clip: best.id, slot: slot)
    }

    private static func nextShortcutRelease(
        eligible: [ShelfClipFacts],
        context: ShelfSuggestionContext,
        ledger: SuggestionLedger,
        calendar: Calendar
    )
    -> ShelfSuggestion? {
        let cutoff = calendar.date(
            byAdding: .day,
            value: -Thresholds.releaseRecentUseDays,
            to: context.now
        ) ?? .distantPast
        let candidates = eligible.filter { clip in
            guard clip.shortcutSlot != nil, clip.isPinned else { return false }
            guard clip.lastUsedAt <= cutoff else { return false }
            let lastUse = [clip.shortcutLastUsedAt, context.armedAt].compactMap(\.self).max() ?? .distantPast
            guard let idleThreshold = calendar.date(
                byAdding: .day,
                value: Thresholds.releaseIdleDays,
                to: lastUse
            ) else { return false }
            return context.now >= idleThreshold && !ledger.isBlocked(
                .shortcutRelease, clip.id, pastes: clip.pasteCount, now: context.now
            )
        }.sorted {
            let u0 = [$0.shortcutLastUsedAt, context.armedAt].compactMap(\.self).max() ?? .distantPast
            let u1 = [$1.shortcutLastUsedAt, context.armedAt].compactMap(\.self).max() ?? .distantPast
            if u0 != u1 { return u0 < u1 }
            return $0.id.uuidString < $1.id.uuidString
        }

        guard let best = candidates.first, let slot = best.shortcutSlot else { return nil }
        let lastUse = [best.shortcutLastUsedAt, context.armedAt].compactMap(\.self).max() ?? .distantPast
        let idleDays = calendar.dateComponents([.day], from: lastUse, to: context.now).day ?? Thresholds
            .releaseIdleDays
        let idleWeeks = max(8, idleDays / 7)
        return .shortcutRelease(clip: best.id, slot: slot, idleWeeks: idleWeeks)
    }

    private static func nextSnippet(
        eligible: [ShelfClipFacts],
        context: ShelfSuggestionContext,
        ledger: SuggestionLedger,
        calendar _: Calendar
    )
    -> ShelfSuggestion? {
        let candidates = eligible.filter { clip in
            guard let representative = clip.familyRepresentative else { return false }
            return clip.shortcutSlot == nil
                && !clip.isPinned
                && (clip.kind == .text || clip.kind == .code)
                && clip.familySize >= Thresholds.familyMinimumSize
                && clip.familyDays >= Thresholds.familyMinimumDays
                && clip.shelfPastesThisRun >= 1
                && !ledger.isBlocked(.snippet, representative, pastes: clip.pasteCount, now: context.now)
        }.sorted {
            if $0.familySize != $1.familySize { return $0.familySize > $1.familySize }
            if $0.lastUsedAt != $1.lastUsedAt { return $0.lastUsedAt > $1.lastUsedAt }
            return $0.id.uuidString < $1.id.uuidString
        }

        guard let best = candidates.first, let representative = best.familyRepresentative else { return nil }
        return .snippet(clip: representative, familySize: best.familySize)
    }
}
