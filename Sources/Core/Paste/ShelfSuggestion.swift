// SPDX-License-Identifier: MIT
import Foundation

public enum ShelfSuggestionScope: Equatable, Sendable {
    case clip
    case system
}

public enum ShelfSuggestionKind: String, CaseIterable, Sendable {
    case shortcutOffer, shortcutReminder, shortcutRelease, snippet
    case syncPostQuantumUpgrade
    case keepRemoteCopies, loadLinkPreviews, shelfShortcut, backUpPinned
    case previousClipShortcut, plainTextShortcut, pasteOneByOne

    /// The usage suggestions of ADR 0012: from the person's own counts, about a setting, once ever.
    public var isUsage: Bool {
        switch self {
        case .keepRemoteCopies, .loadLinkPreviews, .shelfShortcut, .backUpPinned, .previousClipShortcut,
             .plainTextShortcut, .pasteOneByOne: true
        default: false
        }
    }

    public var scope: ShelfSuggestionScope {
        switch self {
        case .shortcutOffer, .shortcutReminder, .shortcutRelease, .snippet: .clip
        case .syncPostQuantumUpgrade, .keepRemoteCopies, .loadLinkPreviews, .shelfShortcut, .backUpPinned,
             .previousClipShortcut, .plainTextShortcut, .pasteOneByOne: .system
        }
    }

    public var countsTowardAutoDisable: Bool {
        scope == .clip
    }

    public var requiresHotkeysAndAccessibility: Bool {
        switch self {
        case .shortcutOffer, .shortcutReminder, .shortcutRelease: true
        case .snippet, .syncPostQuantumUpgrade, .keepRemoteCopies, .loadLinkPreviews, .shelfShortcut, .backUpPinned,
             .previousClipShortcut, .plainTextShortcut, .pasteOneByOne:
            false
        }
    }

    /// Temporary suggestions (such as migration notices) are retired once the transition window closes.
    /// Deleting a retired case is safe because `SuggestionLedger` ignores unknown `ShelfSuggestionKind` raw values.
    public var isTemporary: Bool {
        switch self {
        case .syncPostQuantumUpgrade: true
        case .shortcutOffer, .shortcutReminder, .shortcutRelease, .snippet: false
        case .keepRemoteCopies, .loadLinkPreviews, .shelfShortcut, .backUpPinned, .previousClipShortcut,
             .plainTextShortcut, .pasteOneByOne: false
        }
    }
}

public enum ShelfSuggestion: Equatable, Sendable {
    case shortcutOffer(clip: UUID, slot: Int, pasteCount: Int, isPinned: Bool)
    case shortcutReminder(clip: UUID, slot: Int)
    case shortcutRelease(clip: UUID, slot: Int, idleWeeks: Int)
    case snippet(clip: UUID, familySize: Int)
    case syncPostQuantumUpgrade(epoch: UInt32)
    case keepRemoteCopies(skipped: Int)
    case loadLinkPreviews(links: Int)
    case shelfShortcut(menuBarOpens: Int)
    case backUpPinned(clips: Int)
    case previousClipShortcut(pastes: Int)
    case plainTextShortcut(pastes: Int, keys: String)
    case pasteOneByOne(runs: Int)

    public var clipID: UUID? {
        switch self {
        case let .shortcutOffer(clip, _, _, _): clip
        case let .shortcutReminder(clip, _): clip
        case let .shortcutRelease(clip, _, _): clip
        case let .snippet(clip, _): clip
        case .syncPostQuantumUpgrade, .keepRemoteCopies, .loadLinkPreviews, .shelfShortcut, .backUpPinned,
             .previousClipShortcut, .plainTextShortcut, .pasteOneByOne: nil
        }
    }

    /// Key used in `SuggestionLedger` (clip UUID for clip suggestions; deterministic non-clip UUID for system notices).
    public var ledgerID: UUID {
        if let clipID { return clipID }
        switch self {
        case let .syncPostQuantumUpgrade(epoch):
            let b12 = UInt8((epoch >> 24) & 0xFF)
            let b13 = UInt8((epoch >> 16) & 0xFF)
            let b14 = UInt8((epoch >> 8) & 0xFF)
            let b15 = UInt8(epoch & 0xFF)
            return UUID(uuid: (
                0x50, 0x51, 0x53, 0x59, 0x4E, 0x43, 0x40, 0x01,
                0x80, 0x00, 0x00, 0x00, b12, b13, b14, b15
            ))
        case .keepRemoteCopies, .loadLinkPreviews, .shelfShortcut, .backUpPinned, .previousClipShortcut,
             .plainTextShortcut, .pasteOneByOne:
            return Self.usageLedgerID(kind)
        case .shortcutOffer, .shortcutReminder, .shortcutRelease, .snippet:
            return UUID()
        }
    }

    /// One fixed id per usage kind, so its answer is found again in the ledger and it is never offered twice.
    static func usageLedgerID(_ kind: ShelfSuggestionKind) -> UUID {
        let index: UInt8 = switch kind {
        case .keepRemoteCopies: 1
        case .loadLinkPreviews: 2
        case .shelfShortcut: 3
        case .backUpPinned: 4
        case .previousClipShortcut: 5
        case .plainTextShortcut: 6
        case .pasteOneByOne: 7
        default: 0
        }
        return UUID(uuid: (0x55, 0x53, 0x41, 0x47, 0x45, 0x00, 0x40, 0x01, 0x80, 0, 0, 0, 0, 0, 0, index))
    }

    public var kind: ShelfSuggestionKind {
        switch self {
        case .shortcutOffer: .shortcutOffer
        case .shortcutReminder: .shortcutReminder
        case .shortcutRelease: .shortcutRelease
        case .snippet: .snippet
        case .syncPostQuantumUpgrade: .syncPostQuantumUpgrade
        case .keepRemoteCopies: .keepRemoteCopies
        case .loadLinkPreviews: .loadLinkPreviews
        case .shelfShortcut: .shelfShortcut
        case .backUpPinned: .backUpPinned
        case .previousClipShortcut: .previousClipShortcut
        case .plainTextShortcut: .plainTextShortcut
        case .pasteOneByOne: .pasteOneByOne
        }
    }
}
