// SPDX-License-Identifier: MIT
import Foundation
import PestoCore
import SwiftData
import SwiftUI
import Testing
@testable import Pesto

extension HostedGlobals {
    @Suite("What waits for an answer, and what deletes clips later, asks the History Lock again", .serialized)
    @MainActor
    struct HistoryLockRecheckTests {
        private let key = "biometricLockEnabled"

        @Test("a refused change brings up the lock where the person is, instead of only a message in the shelf")
        func whenAChangeIsRefused_thenTheLockShows() {
            defer { AppDefaults.store.removeObject(forKey: key) }
            let state = AppState()
            AppDefaults.store.set(true, forKey: key)
            #expect(!state.isHistoryLocked)

            state.attempt("Couldn\u{2019}t save the collection") { throw HistoryLockedError() }

            #expect(state.isHistoryLocked)
            #expect(state.lastUserError == HistoryLockedError().localizedDescription)
        }

        @Test("a setting that deletes clips is written while locked only after the person authenticates")
        func whenLocked_thenADeletingSettingAsksFirst() async throws {
            defer {
                AppDefaults.store.removeObject(forKey: key)
                AppDefaults.store.removeObject(forKey: Setting.uitestAuthenticationGranted.name)
            }
            let state = AppState()
            var days = 90
            let binding = Binding(get: { days }, set: { days = $0 }).afterUnlock(state)

            binding.wrappedValue = 30
            #expect(days == 30, "with the lock off it is written at once")

            AppDefaults.store.set(true, forKey: key)
            AppDefaults.store.set(false, for: Setting.uitestAuthenticationGranted)
            binding.wrappedValue = 7
            try await Task.sleep(for: .milliseconds(150))
            #expect(days == 30)
            #expect(state.isHistoryLocked)

            AppDefaults.store.set(true, for: Setting.uitestAuthenticationGranted)
            binding.wrappedValue = 7
            for _ in 0..<100 where days != 7 {
                try await Task.sleep(for: .milliseconds(20))
            }
            #expect(days == 7)
            #expect(!state.isHistoryLocked)
        }

        @Test("a history that locks while a snippet's values are typed pastes nothing, and the lock closes the prompt")
        func whenItLocksDuringFillIn_thenNothingIsPasted() async {
            defer { AppDefaults.store.removeObject(forKey: key) }
            let state = AppState()
            var closed = 0
            state.cancelFillInPrompt = { closed += 1 }
            let items = [PasteStack.Item(previewText: "Hi", payloadKind: .text("Hi {{input:name}}"))]
            let sources = [StackSnippetSource(id: UUID(), isSnippet: true, remembered: [:])]
            var asked = false
            state.askFillIns = { _, _, fills in
                asked = true
                return fills
            }
            #expect(await state.expandedStackItems(items, sources: sources)?.count == 1)

            state.askFillIns = { _, _, fills in
                AppDefaults.store.set(true, forKey: "biometricLockEnabled")
                return fills
            }
            #expect(await state.expandedStackItems(items, sources: sources) == nil)
            #expect(asked)
            #expect(closed > 0)
        }

        @Test("locking closes a snippet's prompt that is open, with no answer")
        func whenItLocks_thenAnOpenPromptCloses() async throws {
            defer { AppDefaults.store.removeObject(forKey: key) }
            let delegate = AppDelegate()
            delegate.wireWindowsOpenedFromShelf()
            let fields = FillInParser.fields(in: "Hi {{input:name}}")
            let answer = Task {
                await delegate.fillInPrompt.ask(
                    title: "Greeting", fields: fields, initial: SnippetFills.initial(for: fields, remembered: [:])
                )
            }
            for _ in 0..<100 where !delegate.fillInPrompt.isShowing {
                try await Task.sleep(for: .milliseconds(10))
            }
            #expect(delegate.fillInPrompt.isShowing)

            AppDefaults.store.set(true, for: Setting.biometricLockEnabled)
            delegate.appState.lockHistory()

            #expect(!delegate.fillInPrompt.isShowing)
            delegate.fillInPrompt.cancel()
            #expect(await answer.value == nil)
        }

        @Test("a shortcut offer accepted as the history locks sets nothing and says why")
        func whenLocked_thenAShortcutOfferIsRefused() async throws {
            defer { AppDefaults.store.removeObject(forKey: key) }
            let locked = try await LockedHistory.make()
            AppDefaults.store.set(2, for: Setting.shelfSuggestionDeclines)
            defer { AppDefaults.store.removeObject(forKey: Setting.shelfSuggestionDeclines.name) }
            locked.state.shelfSuggestion = ShelfSuggestionPresentation(
                suggestion: .shortcutOffer(clip: locked.clipID, slot: 2, pasteCount: 6, isPinned: false),
                isNotice: false
            )

            locked.state.acceptShelfSuggestion()
            for _ in 0..<100 where locked.state.lastUserError == nil {
                try await Task.sleep(for: .milliseconds(10))
            }

            #expect(locked.state.lastUserError == HistoryLockedError().localizedDescription)
            #expect(try locked.clip()?.pinnedHotkeyIndex == nil)
            #expect(AppDefaults.store.value(for: Setting.shelfSuggestionDeclines) == 2)
        }
    }
}
