// SPDX-License-Identifier: MIT
import Foundation

/// The iPhone and iPad library tips that speak from the person's own numbers (ADR 0012). Each is offered once
/// ever and never while the history is locked; the library shows one banner at a time, and the clipboard offer wins.
public enum MobileHabitTips {
    public static let addCopiesCount = 5
    public static let addCopiesDays = 3
    public static let autoFillCount = 6
    public static let autoFillDays = 3
    public static let clipsAtRiskCount = 100
    public static let recentBackupDays = 30

    /// How many copies were added with the Paste button, when that is reason enough to offer adding copies on open.
    public static func addCopiesOnOpen(
        evidence: UsageEvidence, addsCopiesOnOpen: Bool, alreadyShown: Bool, isLocked: Bool, now: Date,
        calendar: Calendar = .current
    )
    -> Int? {
        let enough = evidence.meets(
            .copyAddedByHand, count: addCopiesCount, days: addCopiesDays, now: now, calendar: calendar
        )
        guard enough, !addsCopiesOnOpen, !alreadyShown, !isLocked else { return nil }
        return evidence.count(of: .copyAddedByHand, now: now, calendar: calendar)
    }

    /// The AutoFill tip's second way in: copying from Pesto and leaving it, the habit Keyboard & AutoFill saves.
    public static func offersAutoFillTip(
        evidence: UsageEvidence, alreadyShown: Bool, insertTurnedOff: Bool, isLocked: Bool, now: Date,
        calendar: Calendar = .current
    )
    -> Bool {
        !alreadyShown && !insertTurnedOff && !isLocked
            && evidence.meets(.copiedThenLeft, count: autoFillCount, days: autoFillDays, now: now, calendar: calendar)
    }

    /// How many clips would go with a lost device or a deleted app, when that is worth one reminder.
    public static func clipsAtRisk(
        clips: Int, syncIsOn: Bool, lastBackup: Date?, alreadyShown: Bool, now: Date,
        minimumClips: Int = clipsAtRiskCount
    )
    -> Int? {
        guard clips >= minimumClips, !syncIsOn, !alreadyShown, !isRecentBackup(lastBackup, now: now) else {
            return nil
        }
        return clips
    }

    public static func isRecentBackup(_ date: Date?, now: Date) -> Bool {
        guard let date else { return false }
        return now.timeIntervalSince(date) < TimeInterval(recentBackupDays) * 86_400
    }
}
