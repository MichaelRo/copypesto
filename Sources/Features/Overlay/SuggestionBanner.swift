// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

struct SuggestionBanner: View {
    let presentation: ShelfSuggestionPresentation
    @Environment(AppState.self) private var appState: AppState

    private var symbol: String {
        if presentation.turnedOn != nil { return "checkmark.circle" }
        if presentation.isNotice { return "info.circle" }
        switch presentation.suggestion {
        case .shortcutOffer, .shortcutReminder, .shortcutRelease: return "keyboard"
        case .snippet: return "curlybraces"
        case .syncPostQuantumUpgrade: return "lock.shield"
        case .keepRemoteCopies: return "laptopcomputer.and.iphone"
        case .loadLinkPreviews: return "link"
        case .shelfShortcut: return "keyboard"
        case .backUpPinned: return "externaldrive"
        case .previousClipShortcut, .plainTextShortcut: return "keyboard"
        case .pasteOneByOne: return "square.stack"
        case nil: return "info.circle"
        }
    }

    private var titleText: String {
        if let kind = presentation.turnedOn { return ShelfSuggestionCopy.usageConfirmation(kind) }
        if presentation.isNotice { return ShelfSuggestionCopy.offNoticeTitle }
        guard let suggestion = presentation.suggestion else { return "" }
        switch suggestion {
        case let .shortcutOffer(_, slot, pasteCount, isPinned):
            return ShelfSuggestionCopy.shortcutOfferTitle(
                pasteCount: pasteCount,
                keyString: "⌃\(slot)",
                isPinned: isPinned,
                clipTitle: presentation.clipTitle
            )
        case let .shortcutReminder(_, slot):
            return ShelfSuggestionCopy.reminderTitle(
                shelfPastes: 5,
                keyString: "⌃\(slot)",
                clipTitle: presentation.clipTitle
            )
        case let .shortcutRelease(_, slot, weeks):
            return ShelfSuggestionCopy.dormantTitle(keyString: "⌃\(slot)", weeks: weeks)
        case .snippet:
            return ShelfSuggestionCopy.snippetTitle()
        case .syncPostQuantumUpgrade:
            return ShelfSuggestionCopy.syncPostQuantumUpgradeTitle
        case .keepRemoteCopies, .loadLinkPreviews, .shelfShortcut, .backUpPinned,
             .previousClipShortcut, .plainTextShortcut, .pasteOneByOne:
            return ShelfSuggestionCopy.usageTitle(suggestion) ?? ""
        }
    }

    private var primaryTitle: LocalizedStringKey {
        if presentation.turnedOn != nil { return "Undo" }
        if presentation.isNotice { return "Settings" }
        guard let suggestion = presentation.suggestion else { return "" }
        switch suggestion {
        case let .shortcutOffer(_, slot, _, isPinned):
            return isPinned ? "Use ⌃\(slot)" : "Pin with ⌃\(slot)"
        case .shortcutReminder:
            return "Got It"
        case .shortcutRelease:
            return "Remove Shortcut"
        case .snippet:
            return "Make Snippet\u{2026}"
        case .syncPostQuantumUpgrade:
            return "Open Sync Settings\u{2026}"
        case .keepRemoteCopies:
            return "Keep Them"
        case .loadLinkPreviews:
            return "Turn On"
        case .shelfShortcut:
            return "See Shortcut\u{2026}"
        case .backUpPinned:
            return "Set Up Backup\u{2026}"
        case .previousClipShortcut:
            return "Set Shortcut\u{2026}"
        case .plainTextShortcut, .pasteOneByOne:
            return "Got It"
        }
    }

    private var secondaryTitle: LocalizedStringKey? {
        if presentation.turnedOn != nil { return nil }
        if presentation.isNotice { return "Dismiss" }
        guard let suggestion = presentation.suggestion else { return nil }
        switch suggestion {
        case .shortcutOffer, .snippet, .keepRemoteCopies, .loadLinkPreviews, .shelfShortcut, .backUpPinned,
             .previousClipShortcut:
            return "No Thanks"
        case .plainTextShortcut, .pasteOneByOne:
            return nil
        case .syncPostQuantumUpgrade:
            return "Not Now"
        case .shortcutRelease:
            return "Keep Shortcut"
        case .shortcutReminder:
            return nil
        }
    }

    var body: some View {
        ShelfBannerCapsule(
            symbol: symbol,
            message: titleText,
            primary: .init(title: primaryTitle, identifier: AccessibilityID.shelfSuggestionAcceptButton) {
                if let kind = presentation.turnedOn {
                    appState.undoUsageSuggestion(kind)
                } else if presentation.isNotice {
                    appState.pendingSettingsSection = SettingsSection.general.rawValue
                    appState.openSettingsFromOverlay?()
                    appState.shelfSuggestion = nil
                } else {
                    appState.acceptShelfSuggestion()
                }
            },
            secondary: secondaryTitle.map { title in
                .init(title: title, identifier: AccessibilityID.shelfSuggestionDeclineButton) {
                    if presentation.isNotice {
                        appState.shelfSuggestion = nil
                    } else {
                        appState.declineShelfSuggestion()
                    }
                }
            }
        )
        .accessibilityElement(children: .contain)
        .accessibilityLabel(titleText)
        .accessibilityIdentifier(AccessibilityID.shelfSuggestionBanner)
    }
}
