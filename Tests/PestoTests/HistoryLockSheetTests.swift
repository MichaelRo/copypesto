// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SwiftUI
import Testing
@testable import Pesto

extension HostedGlobals {
    @Suite("An open sheet or draft when the History Lock comes on", .serialized)
    @MainActor
    struct HistoryLockSheetTests {
        private func answers(_ granted: Bool) {
            AppDefaults.store.set(true, for: Setting.biometricLockEnabled)
            AppDefaults.store.set(granted, for: Setting.uitestAuthenticationGranted)
        }

        private func reset() {
            AppDefaults.store.removeObject(forKey: Setting.biometricLockEnabled.name)
            AppDefaults.store.removeObject(forKey: Setting.uitestAuthenticationGranted.name)
        }

        private func show(_ view: some View) -> NSWindow {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 500, height: 500), styleMask: [.titled], backing: .buffered,
                defer: false
            )
            window.isReleasedWhenClosed = false
            window.contentView = SafeHostingView(pesto: view)
            window.contentView?.layoutSubtreeIfNeeded()
            return window
        }

        private func waitUntil(_ condition: () -> Bool) async throws {
            for _ in 0..<100 where !condition() {
                try await Task.sleep(for: .milliseconds(20))
            }
        }

        @Test("a button on an open sheet asks when the lock is due, and leaves the sheet up when refused")
        func whenTheLockIsDue_thenTheSheetAsksWithoutClosing() async {
            defer { reset() }
            let state = AppState()
            #expect(await state.permitsFromOpenSheet(reason: "Restore"), "with the lock off nothing is asked")

            answers(false)
            #expect(await !state.permitsFromOpenSheet(reason: "Restore"))
            #expect(!state.isHistoryLocked, "the lock would have closed the sheet under the question")

            answers(true)
            #expect(await state.permitsFromOpenSheet(reason: "Restore"))
            #expect(!state.refusesHistoryChanges)
        }

        @Test("a button on a sheet the lock already took down does nothing, even with a yes")
        func whenAlreadyLocked_thenTheAnswerIsNo() async {
            defer { reset() }
            let state = AppState()
            answers(true)
            state.checkAndApplyBiometricLock()
            #expect(state.isHistoryLocked)

            #expect(await !state.permitsFromOpenSheet(reason: "Restore"))
            #expect(state.isHistoryLocked)
        }

        @Test("a Touch ID given for one action starts the unlocked time again")
        func whenAuthenticatedForOneAction_thenTheLockStartsOver() {
            defer { reset() }
            let state = AppState()
            state.noteFreshAuthentication()
            answers(true)
            #expect(state.historyLockIsDue, "with the lock off there was no unlock to note")

            state.noteFreshAuthentication()
            #expect(!state.historyLockIsDue)
        }

        @Test("an open Restore sheet closes with the lock; the lost-key window, which has no history to lock, stays")
        func whenItLocks_thenTheRestoreSheetCloses() async throws {
            defer { reset() }
            let locked = try await LockedHistory.make()
            locked.state.completeUnlock()
            var closed = 0
            var lostKeyClosed = 0
            let coordinator = BackupCoordinator(container: locked.container)
            let sheet = show(RestoreSheet(coordinator: coordinator) { closed += 1 }.environment(locked.state))
            let lostKey = show(
                RestoreSheet(coordinator: coordinator, onClose: { lostKeyClosed += 1 }, replacing: {})
                    .environment(locked.state)
            )
            defer {
                sheet.close()
                lostKey.close()
            }
            try await Task.sleep(for: .milliseconds(50))

            locked.state.lockHistory()
            try await waitUntil { closed > 0 }

            #expect(closed == 1)
            #expect(lostKeyClosed == 0)
        }

        @Test("a new snippet's draft is handed over when the lock takes the editor down")
        func whenTheEditorGoes_thenItsDraftIsKept() async throws {
            defer { reset() }
            let state = AppState()
            var kept: SnippetEditorDraft?
            let draft = SnippetEditorDraft.new(text: "Hi {{input:name}}", title: "Greeting")
            let window = show(LockableEditor(draft: draft) { kept = $0 }.environment(state))
            defer { window.close() }
            try await Task.sleep(for: .milliseconds(50))
            #expect(kept == nil)

            answers(true)
            state.lockHistory()
            try await waitUntil { kept != nil }

            #expect(kept == draft)
        }
    }

    private struct LockableEditor: View {
        let draft: SnippetEditorDraft
        let onDisappear: (SnippetEditorDraft) -> Void
        @Environment(AppState.self) private var appState: AppState

        var body: some View {
            if !appState.isHistoryLocked {
                SnippetEditorView(draft: draft, onSave: { _ in }, onCancel: {}, onDisappear: onDisappear)
            }
        }
    }
}
