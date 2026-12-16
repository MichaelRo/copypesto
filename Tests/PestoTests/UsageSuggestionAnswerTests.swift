// SPDX-License-Identifier: MIT
import Foundation
import PestoCore
import Testing
@testable import Pesto

extension HostedGlobals {
    @Suite("Usage suggestion answers", .serialized)
    @MainActor
    struct UsageSuggestionAnswerTests {
        private let keys = [
            Setting.shelfSuggestionLedger.name, Setting.shelfSuggestionDeclines.name,
            Setting.keepsRemoteCopies.name, Setting.linkPreviews.name, Setting.usageSuggestionLastShownAt.name
        ]

        private func resetSettings() {
            for key in keys {
                AppDefaults.store.removeObject(forKey: key)
            }
        }

        private func show(_ suggestion: ShelfSuggestion, on state: AppState) {
            state.shelfSuggestion = ShelfSuggestionPresentation(suggestion: suggestion, clipTitle: nil)
        }

        private var ledger: SuggestionLedger {
            SuggestionLedger(serialized: AppDefaults.store.value(for: Setting.shelfSuggestionLedger))
        }

        @Test("Keep Them turns on copies from other devices and is never offered again")
        func whenKeepThemAccepted_thenSettingOnAndFinal() {
            defer { resetSettings() }
            let state = AppState()
            show(.keepRemoteCopies(skipped: 5), on: state)
            state.acceptShelfSuggestion()
            #expect(AppDefaults.store.value(for: Setting.keepsRemoteCopies))
            #expect(state.shelfSuggestion == nil)
            #expect(ledger.hasAnswer(.keepRemoteCopies, ShelfSuggestion.keepRemoteCopies(skipped: 1).ledgerID))
        }

        @Test("Turn On turns on link previews")
        func whenLinkPreviewsAccepted_thenOn() {
            defer { resetSettings() }
            let state = AppState()
            show(.loadLinkPreviews(links: 7), on: state)
            state.acceptShelfSuggestion()
            #expect(AppDefaults.store.value(for: Setting.linkPreviews))
        }

        @Test("No Thanks changes nothing, is final, and never counts toward turning suggestions off")
        func whenDeclined_thenFinalAndNotCounted() {
            defer { resetSettings() }
            let state = AppState()
            show(.loadLinkPreviews(links: 7), on: state)
            state.declineShelfSuggestion()
            #expect(!AppDefaults.store.value(for: Setting.linkPreviews))
            #expect(AppDefaults.store.value(for: Setting.shelfSuggestionDeclines) == 0)
            #expect(ledger.hasAnswer(.loadLinkPreviews, ShelfSuggestion.loadLinkPreviews(links: 1).ledgerID))
        }

        @Test("the backup suggestion opens the Backup row in Data and sets nothing up")
        func whenBackupAccepted_thenOpensDataBackup() {
            defer { resetSettings() }
            let state = AppState()
            var opened = false
            state.openSettingsFromOverlay = { opened = true }
            show(.backUpPinned(clips: 12), on: state)
            state.acceptShelfSuggestion()
            #expect(opened)
            #expect(state.pendingSettingsSection == SettingsSection.data.rawValue)
            #expect(state.pendingSettingsRow == "Backup")
            #expect(!AutoBackupSettings().isEnabled)
        }
    }
}
