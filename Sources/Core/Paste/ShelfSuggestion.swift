// SPDX-License-Identifier: MIT
import Foundation

public enum ShelfSuggestionScope: Equatable, Sendable {
    case clip
    case system
}

public enum ShelfSuggestionKind: String, CaseIterable, Sendable {
    case shortcutOffer, shortcutReminder, shortcutRelease, snippet
    case syncPostQuantumUpgrade

    public var scope: ShelfSuggestionScope {
        switch self {
        case .shortcutOffer, .shortcutReminder, .shortcutRelease, .snippet: .clip
        case .syncPostQuantumUpgrade: .system
        }
    }

    public var countsTowardAutoDisable: Bool {
        scope == .clip
    }

    public var requiresHotkeysAndAccessibility: Bool {
        switch self {
        case .shortcutOffer, .shortcutReminder, .shortcutRelease: true
        case .snippet, .syncPostQuantumUpgrade: false
        }
    }

    /// Temporary suggestions (such as migration notices) are retired once the transition window closes.
    /// Deleting a retired case is safe because `SuggestionLedger` ignores unknown `ShelfSuggestionKind` raw values.
    public var isTemporary: Bool {
        switch self {
        case .syncPostQuantumUpgrade: true
        case .shortcutOffer, .shortcutReminder, .shortcutRelease, .snippet: false
        }
    }
}

public enum ShelfSuggestion: Equatable, Sendable {
    case shortcutOffer(clip: UUID, slot: Int, pasteCount: Int, isPinned: Bool)
    case shortcutReminder(clip: UUID, slot: Int)
    case shortcutRelease(clip: UUID, slot: Int, idleWeeks: Int)
    case snippet(clip: UUID, familySize: Int)
    case syncPostQuantumUpgrade(epoch: UInt32)

    public var clipID: UUID? {
        switch self {
        case let .shortcutOffer(clip, _, _, _): clip
        case let .shortcutReminder(clip, _): clip
        case let .shortcutRelease(clip, _, _): clip
        case let .snippet(clip, _): clip
        case .syncPostQuantumUpgrade: nil
        }
    }

    /// Key used in `SuggestionLedger` (clip UUID for clip suggestions; deterministic non-clip UUID for system notices).
    public var ledgerID: UUID {
        if let clipID { return clipID }
        switch self {
        case let .syncPostQuantumUpgrade(epoch):
            let e = epoch.bigEndian
            let b12 = UInt8((e >> 0) & 0xFF)
            let b13 = UInt8((e >> 8) & 0xFF)
            let b14 = UInt8((e >> 16) & 0xFF)
            let b15 = UInt8((e >> 24) & 0xFF)
            return UUID(uuid: (
                0x50, 0x51, 0x53, 0x59, 0x4E, 0x43, 0x40, 0x01,
                0x80, 0x00, 0x00, 0x00, b12, b13, b14, b15
            ))
        case .shortcutOffer, .shortcutReminder, .shortcutRelease, .snippet:
            return UUID()
        }
    }

    public var kind: ShelfSuggestionKind {
        switch self {
        case .shortcutOffer: .shortcutOffer
        case .shortcutReminder: .shortcutReminder
        case .shortcutRelease: .shortcutRelease
        case .snippet: .snippet
        case .syncPostQuantumUpgrade: .syncPostQuantumUpgrade
        }
    }
}
