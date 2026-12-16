// SPDX-License-Identifier: MIT
import Foundation

/// How often a few things happened on this device in the past two weeks, so Review Your Setup and the usage
/// suggestions can speak from the person's own numbers ("Pesto skipped 5 copies from your other devices"). It holds
/// counts per local day and the names of review rows already seen: never what was copied, a clip, an app, a device or
/// a time of day. Per device: never synced, exported or backed up.
public struct UsageEvidence: Codable, Equatable, Sendable {
    public enum Kind: String, CaseIterable, Sendable {
        case remoteCopySkipped
        case shelfOpenedFromMenuBar
        case shelfOpenedByShortcut
        case previousClipShelfPaste
        case plainTextShelfPaste
        case plainTextShortcutPaste
        case shelfPasteRun
        case pasteOneByOneUsed
        case copyAddedByHand
        case copiedThenLeft
    }

    public static let windowDays = 14
    /// A copy from Pesto followed by leaving it within this long counts as "copied, then switched apps": the habit
    /// that Keyboard & AutoFill saves.
    public static let copyThenLeaveSeconds: TimeInterval = 60

    public static func countsAsCopiedThenLeft(copiedAt: Date?, leftAt: Date) -> Bool {
        guard let copiedAt else { return false }
        let elapsed = leftAt.timeIntervalSince(copiedAt)
        return elapsed >= 0 && elapsed <= copyThenLeaveSeconds
    }

    /// What a capture counts toward: only the Paste button is "added by hand"; a share, drop or note is not the habit
    /// that adding copies on open replaces.
    public static func kind(forAddedBy method: CaptureMethod) -> Kind? {
        method == .paste ? .copyAddedByHand : nil
    }

    private struct DayCount: Codable, Equatable {
        let day: Int
        var count: Int
    }

    private var counts: [String: [DayCount]] = [:]
    private var seen: [String] = []

    public init() {}

    var storedDayCount: Int {
        counts.values.reduce(0) { $0 + $1.count }
    }

    public mutating func record(_ kind: Kind, at date: Date, calendar: Calendar = .current) {
        let today = Self.dayNumber(of: date, calendar: calendar)
        let oldest = today - Self.windowDays + 1
        for key in counts.keys {
            counts[key]?.removeAll { $0.day < oldest }
        }
        counts = counts.filter { !$0.value.isEmpty }
        var days = counts[kind.rawValue] ?? []
        if let index = days.firstIndex(where: { $0.day == today }) {
            days[index].count += 1
        } else {
            days.append(DayCount(day: today, count: 1))
        }
        counts[kind.rawValue] = days
    }

    public func count(of kind: Kind, now: Date, calendar: Calendar = .current) -> Int {
        recentDays(of: kind, now: now, calendar: calendar).reduce(0) { $0 + $1.count }
    }

    public func activeDays(of kind: Kind, now: Date, calendar: Calendar = .current) -> Int {
        recentDays(of: kind, now: now, calendar: calendar).count
    }

    public func meets(_ kind: Kind, count: Int, days: Int, now: Date, calendar: Calendar = .current) -> Bool {
        self.count(of: kind, now: now, calendar: calendar) >= count
            && activeDays(of: kind, now: now, calendar: calendar) >= days
    }

    public func hasSeen(_ choice: String) -> Bool {
        seen.contains(choice)
    }

    public mutating func markSeen(_ choice: String) {
        guard !seen.contains(choice) else { return }
        seen.append(choice)
    }

    private func recentDays(of kind: Kind, now: Date, calendar: Calendar) -> [DayCount] {
        let today = Self.dayNumber(of: now, calendar: calendar)
        return (counts[kind.rawValue] ?? []).filter { $0.day > today - Self.windowDays && $0.day <= today }
    }

    private static func dayNumber(of date: Date, calendar: Calendar) -> Int {
        let origin = calendar.startOfDay(for: Date(timeIntervalSinceReferenceDate: 0))
        return calendar.dateComponents([.day], from: origin, to: calendar.startOfDay(for: date)).day ?? 0
    }
}
