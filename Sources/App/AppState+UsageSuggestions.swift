// SPDX-License-Identifier: MIT
import PestoCore

/// What the usage suggestions keep between shelf opens: the live store counts and the current run of shelf pastes.
struct UsageHabits {
    var counts: SetupReviewCounts?
    var run = ShelfPasteRun()
}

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
    /// in Settings where the choice lives. Pesto never sets a shortcut or a backup for the person (ADR 0012).
    func acceptUsageSuggestion(_ suggestion: ShelfSuggestion) {
        switch suggestion {
        case .keepRemoteCopies:
            turnOn(Setting.keepsRemoteCopies, for: .keepRemoteCopies)
        case .loadLinkPreviews:
            turnOn(Setting.linkPreviews, for: .loadLinkPreviews)
        case .shelfShortcut:
            openSettingsForSuggestion(.shortcuts, row: "Open the shelf shortcut")
        case .backUpPinned:
            openSettingsForSuggestion(.data, row: "Backup")
        case .previousClipShortcut:
            openSettingsForSuggestion(.shortcuts, row: "Quick paste shortcut")
        default:
            shelfSuggestion = nil
        }
    }

    /// The setting goes back to never chosen; the answer stays, so the suggestion is not offered again.
    func undoUsageSuggestion(_ kind: ShelfSuggestionKind) {
        switch kind {
        case .keepRemoteCopies: AppDefaults.store.removeValue(for: Setting.keepsRemoteCopies)
        case .loadLinkPreviews: AppDefaults.store.removeValue(for: Setting.linkPreviews)
        default: break
        }
        shelfSuggestion = nil
        Announcer.announce(String(localized: "Undone."))
    }

    /// Turns the setting on and turns the capsule into its confirmation, which leaves by itself after 8 seconds.
    private func turnOn(_ key: SettingKey<Bool>, for kind: ShelfSuggestionKind) {
        AppDefaults.store.set(true, for: key)
        let confirmation = ShelfSuggestionPresentation.confirming(kind)
        shelfSuggestion = confirmation
        Announcer.announce(ShelfSuggestionCopy.usageConfirmation(kind))
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(8))
            if self?.shelfSuggestion == confirmation { self?.shelfSuggestion = nil }
        }
    }

    /// Counts what a shelf paste says about habits (ADR 0012): the clip before the newest is what Paste the Previous
    /// Clip pastes; the newest as plain text is what the plain-text shortcut pastes; quick pastes in a row are what
    /// Paste One by One does. Read before the paste moves the clip to the front.
    func noteShelfPasteHabits(_ item: ClipboardItem, plainText: Bool) {
        let newest = historyStore?.items.prefix(2).map(\.id) ?? []
        let evidence = UsageEvidenceStore()
        if newest.count == 2, newest[1] == item.id { evidence.record(.previousClipShelfPaste) }
        if plainText, newest.first == item.id { evidence.record(.plainTextShelfPaste) }
        if usageHabits.run.notePaste(at: .now) { evidence.record(.shelfPasteRun) }
    }

    private func openSettingsForSuggestion(_ section: SettingsSection, row: String) {
        shelfSuggestion = nil
        pendingSettingsRow = row
        pendingSettingsSection = section.rawValue
        close()
        openSettingsFromOverlay?()
    }
}
