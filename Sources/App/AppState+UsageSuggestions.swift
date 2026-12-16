// SPDX-License-Identifier: MIT
import PestoCore

extension AppState {
    /// A suggestion about the app rather than a clip: recorded as accepted at once, so it is never offered again.
    func acceptSystemSuggestion(_ suggestion: ShelfSuggestion) {
        var ledger = SuggestionLedger(serialized: AppDefaults.store.value(for: Setting.shelfSuggestionLedger))
        ledger.resolve(suggestion.kind, suggestion.ledgerID, as: .accepted)
        AppDefaults.store.set(ledger.serialized, for: Setting.shelfSuggestionLedger)
        if case .syncPostQuantumUpgrade = suggestion {
            pendingSettingsSection = SettingsSection.data.rawValue
            close()
            openSettingsFromOverlay?()
        } else {
            acceptUsageSuggestion(suggestion)
        }
    }

    /// Keep Them and Turn On change one setting the person can change back in Settings; the two others open the place
    /// in Settings where the choice lives. Pesto never sets a shortcut or a backup for the person (ADR 0125).
    func acceptUsageSuggestion(_ suggestion: ShelfSuggestion) {
        switch suggestion {
        case .keepRemoteCopies:
            AppDefaults.store.set(true, for: Setting.keepsRemoteCopies)
            shelfSuggestion = nil
            Announcer.announce(String(localized: "Pesto keeps copies from your other devices now."))
            showUserMessage(
                String(localized: "Copies from your other devices are kept. Settings, Privacy, changes it.")
            )
        case .loadLinkPreviews:
            AppDefaults.store.set(true, for: Setting.linkPreviews)
            shelfSuggestion = nil
            Announcer.announce(String(localized: "Link previews are on."))
            showUserMessage(String(localized: "Link previews are on. Settings, Privacy, changes it."))
        case .shelfShortcut:
            openSettingsForSuggestion(.shortcuts, row: "Open the shelf shortcut")
        case .backUpPinned:
            openSettingsForSuggestion(.data, row: "Backup")
        default:
            shelfSuggestion = nil
        }
    }

    private func openSettingsForSuggestion(_ section: SettingsSection, row: String) {
        shelfSuggestion = nil
        pendingSettingsRow = row
        pendingSettingsSection = section.rawValue
        close()
        openSettingsFromOverlay?()
    }
}
