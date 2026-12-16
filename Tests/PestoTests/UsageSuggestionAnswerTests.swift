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
            Setting.keepsRemoteCopies.name, Setting.linkPreviews.name, Setting.usageSuggestionLastShownAt.name,
            Setting.usageEvidence.name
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
            #expect(state.shelfSuggestion == .confirming(.keepRemoteCopies), "the capsule says what changed")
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

        @Test("the previous-clip suggestion opens its shortcut row and sets nothing")
        func whenPreviousClipAccepted_thenOpensShortcutRow() {
            defer { resetSettings() }
            let state = AppState()
            var opened = false
            state.openSettingsFromOverlay = { opened = true }
            show(.previousClipShortcut(pastes: 6), on: state)
            state.acceptShelfSuggestion()
            #expect(opened)
            #expect(state.pendingSettingsSection == SettingsSection.shortcuts.rawValue)
            #expect(state.pendingSettingsRow == "Quick paste shortcut")
            #expect(GlobalShortcut.pastePrevious.binding(in: AppDefaults.store) == nil)
        }

        @Test("Got It on a tip closes it and is final")
        func whenTipAcknowledged_thenFinal() {
            defer { resetSettings() }
            let state = AppState()
            show(.pasteOneByOne(runs: 3), on: state)
            state.acceptShelfSuggestion()
            #expect(state.shelfSuggestion == nil)
            #expect(ledger.hasAnswer(.pasteOneByOne, ShelfSuggestion.pasteOneByOne(runs: 1).ledgerID))
        }

        @Test("three shelf pastes in a row count one run of the habit Paste One by One serves")
        func whenThreeQuickShelfPastes_thenOneRunCounted() {
            defer { resetSettings() }
            let state = AppState()
            let item = ClipboardItem(
                type: .text, previewText: "", contentHash: "h", byteSize: 1, deviceID: "test", sequenceNumber: 1
            )
            for _ in 0..<4 {
                state.noteShelfPasteHabits(item, plainText: false)
            }
            #expect(UsageEvidenceStore().evidence.count(of: .shelfPasteRun, now: .now) == 1)
        }

        @Test("Undo after Keep Them puts the setting back to never chosen and keeps the answer final")
        func whenUndone_thenNeverChosenAndStillFinal() {
            defer { resetSettings() }
            let state = AppState()
            show(.keepRemoteCopies(skipped: 5), on: state)
            state.acceptShelfSuggestion()
            state.undoUsageSuggestion(.keepRemoteCopies)
            #expect(!AppDefaults.store.hasValue(for: Setting.keepsRemoteCopies))
            #expect(state.shelfSuggestion == nil)
            #expect(ledger.hasAnswer(.keepRemoteCopies, ShelfSuggestion.keepRemoteCopies(skipped: 1).ledgerID))
        }
    }
}
