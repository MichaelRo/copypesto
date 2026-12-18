// SPDX-License-Identifier: MIT
import Foundation

/// What the usage suggestions read besides `UsageEvidence`: settings the person never chose about, and live counts.
public struct UsageSuggestionFacts: Equatable, Sendable {
    /// No value was ever stored: a Mac set up before ADR 0012 that was never offered copies from other devices.
    public var remoteCopiesNeverChosen = false
    public var linkPreviewsNeverChosen = false
    public var linksCopied = SetupFacts.Count(total: 0, days: 0)
    public var backupIsSetUp = true
    public var pinned = 0
    /// Whether Paste the Previous Clip has a shortcut (it has none by default).
    public var previousClipShortcutSet = true
    /// Paste as Plain Text's keys as glyphs, nil when the person turned the shortcut off.
    public var plainTextShortcutKeys: String?

    public init() {}

    /// Off with nothing stored: `OnboardingDefaults` writes `true` for a new Mac and a person's own Off is stored, so
    /// only a Mac set up before ADR 0012 that never touched the switch is left. Such a Mac may be asked once.
    public static func isNeverChosen(_ key: SettingKey<Bool>, in defaults: UserDefaults) -> Bool {
        !defaults.hasValue(for: key) && !defaults.value(for: key)
    }
}

/// The usage suggestions of ADR 0012, shown in the shelf's suggestion capsule. Each is offered once ever, at least
/// seven days after the last one, and only when no clip suggestion is waiting (`ShelfSuggestionPolicy` asks this
/// last, and its own once-a-day cooldown covers both).
public enum UsageSuggestionPolicy {
    public static let minimumDaysBetween = 7
    public static let backupPinnedThreshold = 10

    public static func next(
        facts: UsageSuggestionFacts,
        evidence: UsageEvidence,
        ledger: SuggestionLedger,
        lastUsageShownAt: Date?,
        now: Date,
        calendar: Calendar = .current
    )
    -> ShelfSuggestion? {
        if let lastUsageShownAt,
           now.timeIntervalSince(lastUsageShownAt) < TimeInterval(minimumDaysBetween) * 86_400
        {
            return nil
        }
        let candidates = candidates(facts: facts, evidence: evidence, now: now, calendar: calendar)
        return candidates.first { !ledger.hasAnswer($0.kind, $0.ledgerID) }
    }

    private static func candidates(
        facts: UsageSuggestionFacts, evidence: UsageEvidence, now: Date, calendar: Calendar
    )
    -> [ShelfSuggestion] {
        var found: [ShelfSuggestion] = []
        if facts.remoteCopiesNeverChosen,
           evidence.meets(.remoteCopySkipped, count: 3, days: 2, now: now, calendar: calendar)
        {
            found.append(.keepRemoteCopies(skipped: evidence.count(
                of: .remoteCopySkipped,
                now: now,
                calendar: calendar
            )))
        }
        if facts.linkPreviewsNeverChosen, facts.linksCopied.total >= 5, facts.linksCopied.days >= 3 {
            found.append(.loadLinkPreviews(links: facts.linksCopied.total))
        }
        if !facts.backupIsSetUp, facts.pinned >= backupPinnedThreshold {
            found.append(.backUpPinned(clips: facts.pinned))
        }
        if evidence.meets(.shelfOpenedFromMenuBar, count: 5, days: 3, now: now, calendar: calendar),
           evidence.count(of: .shelfOpenedByShortcut, now: now, calendar: calendar) == 0
        {
            found.append(.shelfShortcut(
                menuBarOpens: evidence.count(of: .shelfOpenedFromMenuBar, now: now, calendar: calendar)
            ))
        }
        found += shortcutTips(facts: facts, evidence: evidence, now: now, calendar: calendar)
        return found
    }

    /// Tips for what the person already does by hand from the shelf, never once they use the faster way.
    private static func shortcutTips(
        facts: UsageSuggestionFacts, evidence: UsageEvidence, now: Date, calendar: Calendar
    )
    -> [ShelfSuggestion] {
        var found: [ShelfSuggestion] = []
        if !facts.previousClipShortcutSet,
           evidence.meets(.previousClipShelfPaste, count: 5, days: 3, now: now, calendar: calendar)
        {
            found.append(.previousClipShortcut(
                pastes: evidence.count(of: .previousClipShelfPaste, now: now, calendar: calendar)
            ))
        }
        if let keys = facts.plainTextShortcutKeys,
           evidence.meets(.plainTextShelfPaste, count: 5, days: 3, now: now, calendar: calendar),
           evidence.count(of: .plainTextShortcutPaste, now: now, calendar: calendar) == 0
        {
            found.append(.plainTextShortcut(
                pastes: evidence.count(of: .plainTextShelfPaste, now: now, calendar: calendar), keys: keys
            ))
        }
        if evidence.meets(.shelfPasteRun, count: 3, days: 2, now: now, calendar: calendar),
           evidence.count(of: .pasteOneByOneUsed, now: now, calendar: calendar) == 0
        {
            found.append(.pasteOneByOne(runs: evidence.count(of: .shelfPasteRun, now: now, calendar: calendar)))
        }
        return found
    }
}
