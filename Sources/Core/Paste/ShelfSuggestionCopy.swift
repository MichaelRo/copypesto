// SPDX-License-Identifier: MIT
import Foundation

public enum ShelfSuggestionCopy {
    public static func shortcutOfferTitle(
        pasteCount: Int,
        keyString: String,
        isPinned: Bool,
        clipTitle: String? = nil
    )
    -> String {
        let subject = quotedSubject(clipTitle)
        if let subject {
            if isPinned {
                return String(
                    localized:
                    "You have pasted \(subject) \(pasteCount) times. Paste it from any app with \(keyString)?"
                )
            }
            return String(
                localized:
                "You have pasted \(subject) \(pasteCount) times. Pin it and paste it from any app with \(keyString)?"
            )
        }
        if isPinned {
            return String(
                localized: "You have pasted this clip \(pasteCount) times. Paste it from any app with \(keyString)?"
            )
        }
        return String(
            localized:
            "You have pasted this clip \(pasteCount) times. Pin it and paste it from any app with \(keyString)?"
        )
    }

    public static func dormantTitle(keyString: String, weeks: Int) -> String {
        String(
            localized: "You have not used \(keyString) in \(weeks) weeks. Remove the shortcut? The clip stays pinned."
        )
    }

    public static func reminderTitle(shelfPastes: Int, keyString: String, clipTitle: String? = nil) -> String {
        if let subject = quotedSubject(clipTitle) {
            return String(
                localized:
                "You pasted \(subject) from the shelf \(shelfPastes) times. \(keyString) pastes it from any app."
            )
        }
        return String(
            localized: "You pasted this clip from the shelf \(shelfPastes) times. \(keyString) pastes it from any app."
        )
    }

    private static func quotedSubject(_ clipTitle: String?) -> String? {
        guard let trimmed = clipTitle?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else { return nil }
        return "\u{201C}\(trimmed)\u{201D}"
    }

    public static func snippetTitle() -> String {
        String(localized: "These clips look alike. Make one snippet with a fill-in for what changes?")
    }

    public static var offNoticeTitle: String {
        String(localized: "Suggestions are off. Turn them back on in Settings, under General.")
    }

    public static var syncPostQuantumUpgradeTitle: String {
        String(
            localized: "Sync now supports post-quantum encryption. Reset Sync in Settings to rotate your sync key."
        )
    }

    /// The capsule's line for a usage suggestion (ADR 0125): Pesto is the subject when Pesto acted, "you" when the
    /// person did, and it never says what was copied, only how many.
    public static func usageTitle(_ suggestion: ShelfSuggestion) -> String? {
        switch suggestion {
        case let .keepRemoteCopies(skipped):
            String(localized: "Pesto skipped \(skipped) copies from your other devices. Keep them?")
        case let .loadLinkPreviews(links):
            String(localized: "You copied \(links) links. Show each page\u{2019}s title and picture?")
        case let .shelfShortcut(opens):
            String(
                localized: "You opened the shelf from the menu bar \(opens) times. A shortcut opens it from any app."
            )
        case let .backUpPinned(clips):
            String(localized: "\(clips) pinned clips are only on this Mac. Back them up?")
        default:
            nil
        }
    }
}
