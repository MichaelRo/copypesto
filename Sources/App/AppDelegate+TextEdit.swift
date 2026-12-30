// SPDX-License-Identifier: MIT
import AppKit
import PestoCore

@MainActor
extension AppDelegate {
    /// Settings opens from the shelf after it has closed; Edit Text opens above the shelf.
    func wireWindowsOpenedFromShelf() {
        appState.openSettingsFromOverlay = { [weak self] in
            guard let self else { return }
            let shelfFrame = self.overlayWindowController?.overlayWindow.frame
            self.appState.close(.afterHide { [weak self] in self?.openSettingsWindow(shelfFrame: shelfFrame) })
        }
        appState.cancelFillInPrompt = { [weak self] in self?.fillInPrompt.cancel() }
        appState.openTextEditor = { [weak self] item, shown in self?.requestTextEdit(of: item, secretShown: shown) }
        appState.closeTextEditor = { [weak self] in self?.textEditController.close() }
        appState.clipWindow = { [weak self] in self?.textEditController.window }
        appState.openNewClip = { [weak self] collectionID in self?.requestNewClip(collectionID: collectionID) }
        appState.openNewSnippet = { [weak self] in self?.requestNewSnippet() }
        appState.closeNewClip = { [weak self] in self?.newClipController.close() }
    }

    func makeNewClipController() -> NewClipWindowController {
        NewClipWindowController(
            appState: appState,
            present: { [weak self] in self?.presentTextEditor($0) },
            didClose: { [weak self] in
                self?.appState.isNewClipOpen = false
                self?.updateActivationPolicy()
                self?.appState.onRestoreKeyFocus?()
            }
        )
    }

    func requestNewClip(collectionID: UUID?) {
        guard !appState.isHistoryLockedNow() else { return }
        appState.isNewClipOpen = true
        newClipController.open(mode: .clip(collectionID: collectionID))
    }

    func requestNewSnippet() {
        guard !appState.isHistoryLockedNow() else { return }
        appState.isNewClipOpen = true
        newClipController.open(mode: .snippet)
    }

    func makeTextEditController() -> TextEditWindowController {
        TextEditWindowController(
            appState: appState,
            present: { [weak self] in self?.presentTextEditor($0) },
            didClose: { [weak self] in
                guard let self else { return }
                self.appState.isTextEditorOpen = false
                self.updateActivationPolicy()
                if let origin = self.textEditOrigin, origin.isVisible {
                    origin.makeKeyAndOrderFront(nil)
                } else {
                    self.appState.onRestoreKeyFocus?()
                }
                self.textEditOrigin = nil
            }
        )
    }

    /// The Clip window for any clip (ADR 0016), above the shelf without closing it. Its text is editable only when Edit
    /// Text would be (ADR 0016) and the clip is no secret or its secret is shown on its card (that Show already asked
    /// for Touch ID): a hidden clip's text is never read here. Editable clips focus the text field by default so ⌘I
    /// and the Edit menu command behave identically without revealing hidden secrets.
    func requestTextEdit(of item: ClipboardItem, secretShown: Bool, focusesText: Bool? = nil) {
        guard !appState.isHistoryLockedNow() else { return }
        let nsfwMode = NSFWMode(rawValue: AppDefaults.store.value(for: Setting.nsfwMode)) ?? .blur
        let isNSFWAllowed = !item.isCoveredByContentFilter(in: nsfwMode)
            || appState.revealedCoverIDs.contains(item.id)
        let isSecretRevealed = secretShown || appState.revealedSecretIDs.contains(item.id)
        let editable = isNSFWAllowed
            && (item.sensitivityRaw == nil || isSecretRevealed)
            && TextEditOutcome.isEditable(type: item.type, analysisPending: item.analysisPending)
            && item.byteSize <= TextEditPolicy.maxEditableBytes
        let text = editable ? item.blob?.decryptedText() : nil
        textEditOrigin = !appState.isOverlayVisible && NSApp.keyWindow === settingsWindow ? settingsWindow : nil
        appState.isTextEditorOpen = true
        textEditController.open(
            clipID: item.id,
            text: text ?? "",
            revision: item.contentHash,
            isMonospaced: item.type == .code || item.type == .color,
            isEditable: text != nil,
            focusesText: (focusesText ?? true) && text != nil,
            isPinned: item.isPinned
        )
    }

    /// What quitting waits for: the Clip window's typed text is saved (ADR 0016: there is no Save to forget), then
    /// Clear on Quit runs. Nil when there is nothing to wait for.
    func workBeforeQuitting() -> (@MainActor () async -> Void)? {
        let editing = textEditController.model.flatMap { $0.hasUnsavedChanges ? $0 : nil }
        let clears = LaunchMode.current.bootsAppServices && ClearOnQuitPolicy.shouldClear(
            enabled: AppDefaults.store.value(for: Setting.clearOnQuit), hasStorage: storageService != nil,
            keyUnresolved: appState.isEncryptionKeyUnresolved
        )
        guard editing != nil || clears else { return nil }
        return { [weak self] in
            if let editing { await editing.saveIfChanged() }
            if clears { await self?.clearNonPinnedAndTempFiles("clearOnQuit deletion") }
        }
    }

    func presentTextEditor(_ window: NSWindow) {
        // One step above the shelf and Floating Window (`.floating`) so Clip Details stays legible above them,
        // while staying well below `QLPreviewPanel` (`previewLevel` = max visible + 1).
        window.level = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)
        if !appState.isOverlayVisible {
            NSApp.setActivationPolicy(.regular)
        }
        bringToFront(window)
    }
}
