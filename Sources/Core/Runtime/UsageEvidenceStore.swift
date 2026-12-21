// SPDX-License-Identifier: MIT
import Foundation
import Synchronization

/// Where `UsageEvidence` is kept: one JSON value in the preferences, under `Setting.usageEvidence`.
public final class UsageEvidenceStore: Sendable {
    /// One lock around every read-modify-write, so two counts made at once never lose an update.
    private let defaults: Mutex<Box>
    private let calendar: Calendar

    /// `UserDefaults` is documented as thread-safe; the lock orders our read-modify-write sequences, not its storage.
    /// `UserDefaults` is documented thread-safe; callers also hold the outer `Mutex` to order read-modify-write
    /// sequences.
    private struct Box: @unchecked Sendable {
        let defaults: UserDefaults
    }

    public init(defaults: UserDefaults = AppDefaults.store, calendar: Calendar = .current) {
        self.defaults = Mutex(Box(defaults: defaults))
        self.calendar = calendar
    }

    public var evidence: UsageEvidence {
        defaults.withLock { Self.load($0.defaults) }
    }

    public func record(_ kind: UsageEvidence.Kind, at date: Date = .now) {
        let calendar = calendar
        update { $0.record(kind, at: date, calendar: calendar) }
    }

    public func markSeen(_ choice: String) {
        update { $0.markSeen(choice) }
    }

    public func wipe() {
        defaults.withLock { $0.defaults.removeValue(for: Setting.usageEvidence) }
    }

    private func update(_ change: (inout UsageEvidence) -> Void) {
        defaults.withLock { box in
            var current = Self.load(box.defaults)
            change(&current)
            Self.save(current, to: box.defaults)
        }
    }

    private static func load(_ defaults: UserDefaults) -> UsageEvidence {
        let stored = defaults.value(for: Setting.usageEvidence)
        guard !stored.isEmpty,
              let evidence = try? JSONDecoder().decode(UsageEvidence.self, from: Data(stored.utf8)) else
        {
            return UsageEvidence()
        }
        return evidence
    }

    private static func save(_ evidence: UsageEvidence, to defaults: UserDefaults) {
        guard let data = try? JSONEncoder().encode(evidence),
              let text = String(bytes: data, encoding: .utf8) else { return }
        defaults.set(text, for: Setting.usageEvidence)
    }
}

/// What a wipe of the history or Reset Suggestions empties: the suggestion ledger, the run of declines and the usage
/// evidence, always together, so no path forgets one of them.
public enum SuggestionWipe {
    public static func wipe(defaults: UserDefaults = AppDefaults.store) {
        defaults.set("", for: Setting.shelfSuggestionLedger)
        defaults.set(0, for: Setting.shelfSuggestionDeclines)
        UsageEvidenceStore(defaults: defaults).wipe()
    }
}
