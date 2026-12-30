// SPDX-License-Identifier: MIT
import AppKit
import PestoCore

/// A paste stack (ADR 0009): the first clip is pasted when the shelf closes, then each plain ⌘V, in any app, pastes the
/// next one, because Pesto puts it on the pasteboard as soon as the one before has been read. Without Accessibility
/// Pesto cannot see the keystroke, and ⇧⌘V pastes the next clip as it did before.
@MainActor
extension AppDelegate {
    func stackAfterFirstPaste(_ updated: PasteStack?) {
        guard let updated else { return }
        if updated.isComplete {
            finishStack(showing: updated)
            return
        }
        let watches = AccessibilityAccess.isTrusted
        stackHUDController.onCancel = { [weak self] in self?.cancelStack() }
        stackHUDController.show(stack: updated, pastesWithCommandV: watches, isCovered: isContentCoveredNow)
        guard watches else { return }
        stackSession.watch { [weak self] in self?.stackUserPasted() }
        pressAdvanceKey(after: updated)
        prepareNextStackItem()
    }

    /// The person pressed ⌘V and the app pasted the clip that was ready: move on to the one after.
    func stackUserPasted() {
        guard appState.activeStack != nil else {
            stackSession.stop()
            return
        }
        let pastedSourceID = appState.activeStack?.current?.sourceItemID
        appState.activeStack?.advance()
        if let pastedSourceID {
            Task { await appState.noteAnswerPasted(from: pastedSourceID) }
        }
        guard let updated = appState.activeStack else { return }
        if updated.isComplete {
            finishStack(showing: updated)
            return
        }
        stackHUDController.show(stack: updated, pastesWithCommandV: true, isCovered: isContentCoveredNow)
        pressAdvanceKey(after: updated)
        prepareNextStackItem()
    }

    func cancelStack() {
        appState.activeStack = nil
        stackSession.stop()
        stackHUDController.hide()
    }

    private func finishStack(showing stack: PasteStack) {
        appState.activeStack = nil
        stackSession.stop()
        stackHUDController.update(stack: stack)
    }

    /// Tab or Return in the target app after a clip, so the next ⌘V lands in the next field (ADR 0009). Called only
    /// while clips are left; the key goes before the next clip is written, and the app reads the keys in order.
    private func pressAdvanceKey(after stack: PasteStack) {
        let stored = AppDefaults.store.value(for: Setting.stackAdvanceKey)
        let key = StackAdvanceKey(rawValue: stored) ?? .none
        let trusted = AccessibilityAccess.isTrusted
        guard key.shouldPress(isLastItem: stack.isComplete, canPostEvents: trusted) else { return }
        stackSession.pressAfterCommandRelease(key)
    }

    private func prepareNextStackItem() {
        stackSession.prepare { [weak self] in
            guard let self, let next = appState.activeStack?.current else { return }
            writeStackItemToPasteboard(next)
        }
    }

    @objc
    func statusCancelStack() {
        cancelStack()
    }
}
