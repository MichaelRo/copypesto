// SPDX-License-Identifier: MIT
import AppKit
import os
import PestoCore
import SwiftData
import SwiftUI

// MARK: - Paste flow

@MainActor
extension AppDelegate {
    /// Called by `AppState.onOverlayHidden` every time `isOverlayVisible` is set to `false`.
    /// Hides the panel and then does what the close was for (`ShelfExit`): paste a clip, run an action, start a stack,
    /// or nothing.
    func handleOverlayHidden() {
        appState.pasteCoordinator.focusRestoration.markHidden()
        switch appState.takePendingExit() {
        case let .paste(item, payloadKind): hideThenPaste(item, payloadKind)
        case let .afterHide(action): hideShelf(completion: action)
        case .startStack:
            hideShelf(completion: nil)
            pasteNextStackItem()
        case .dismissed:
            appState.pendingImageCompanion = nil
            Self.pasteLogger.log("[paste] overlay hidden with no chosen clip (no paste expected)")
            hideShelf(completion: nil)
        }
    }

    private func hideShelf(completion: (() -> Void)?) {
        if let controller = overlayWindowController {
            controller.hide(completion: completion)
        } else {
            completion?()
        }
    }

    private func hideThenPaste(_ item: ClipboardItem, _ chosen: PasteCoordinator.PayloadKind) {
        if overlayWindowController?.overlayWindow.isVisible != true {
            appState.pasteCoordinator.focusRestoration.capture()
        }
        // If the Mac sleeps or locks before the hide animation finishes, this selection is stale.
        let requestedAtEpoch = pasteTasks.interruptionEpoch
        // Fire paste in the hide() completion block, which runs after orderOut(nil).
        // This is deterministic: the target window has already reclaimed key status by
        // the time executePaste runs, so CGEvent Cmd+V always goes to the right app.
        Self.pasteLogger.log("[paste] overlay hidden with a chosen clip — scheduling paste in hide completion")
        let doPaste = { [weak self] in
            guard let self else { return }
            Self.pasteLogger.log("[paste] hide() completion fired — launching paste task")
            // runPasteTask starts the paste through pasteTasks so the wake/lock handler
            // can cancel it before the FocusRestoration sleep completes.
            runPasteTask(.overlaySelect(itemID: item.id), requestedAtEpoch: requestedAtEpoch) { delegate in
                await delegate.executeExpandedPaste(from: chosen, of: item, allowsWelcomePractice: true)
            }
            // deleteIfExpired captures ClipboardItem (non-Sendable); run synchronously
            // here rather than inside the Task to avoid a Sendable crossing.
            deleteIfExpired(item)
        }
        if let controller = overlayWindowController {
            controller.hide(immediately: true, completion: doPaste)
        } else {
            doPaste()
        }
    }

    /// Pastes the current stack item, advances the index, and updates the HUD.
    /// Called both when the stack is first activated (overlay close) and on each subsequent ⇧⌘V.
    func pasteNextStackItem() {
        guard let stack = appState.activeStack, let item = stack.current else {
            cancelStack()
            return
        }
        let position = stack.currentIndex
        writeStackItemToPasteboard(item)
        appState.activeStack?.advance()
        let updatedStack = appState.activeStack
        appState.pasteCoordinator.focusRestoration.capture()
        runPasteTask(.stackAdvance(position: position)) { delegate in
            let outcome = await delegate.appState.pasteCoordinator.executePaste(payload: item.payloadKind)
            if outcome != .requiresManualPaste, let sourceID = item.sourceItemID {
                Task { await delegate.appState.noteAnswerPasted(from: sourceID) }
            }
            delegate.stackAfterFirstPaste(delegate.appState.activeStack ?? updatedStack)
            return outcome
        }
    }

    func writeStackItemToPasteboard(_ item: PasteStack.Item) {
        appState.writeStackItem(item)
    }

    func deleteIfExpired(_ item: ClipboardItem) {
        guard !item.isPinned, let expiry = item.expiresAt, expiry == .distantPast || expiry <= .now,
              let service = storageService else { return }
        let id = item.id
        Task {
            do {
                try await service.deleteItem(id: id)
            } catch {
                let desc = error.localizedDescription
                Self.logger.error("deleteIfExpired failed for \(id, privacy: .private): \(desc, privacy: .public)")
            }
        }
    }

    /// Expands placeholders (if any) and executes the paste, overlapping XPC image-companion encoding with window
    /// activation so large image pastes do not wait serially for both.
    func executeExpandedPaste(
        from chosen: PasteCoordinator.PayloadKind,
        of item: ClipboardItem,
        allowsWelcomePractice: Bool = false
    ) async
        -> PasteCoordinator.Outcome?
    {
        guard let (payloadKind, caretOffset) = await expandedPayload(
            from: chosen, of: item, attachImageCompanions: false
        ) else {
            return nil
        }
        if allowsWelcomePractice, pastesIntoWelcome {
            appState.pendingImageCompanion = nil
            return practicePaste(payloadKind)
        }
        if payloadKind == .nonText {
            let itemID = item.id
            let isProtected = item.sensitivityRaw != nil
            return await appState.pasteCoordinator.executePaste(
                payload: payloadKind,
                caretOffsetFromEnd: caretOffset,
                beforeKeystroke: { @MainActor [weak self] in
                    guard let self else { return }
                    await self.appState.attachStagedImageCompanionsIfNeeded(for: itemID, isProtected: isProtected)
                }
            )
        }
        return await appState.pasteCoordinator.executePaste(payload: payloadKind, caretOffsetFromEnd: caretOffset)
    }

    /// The payload with a snippet's placeholders filled in, and how far the caret must move back afterwards. A snippet
    /// that asks for values shows the prompt first; nil means the person cancelled it, or the paste was.
    func expandedPayload(
        from payload: PasteCoordinator.PayloadKind,
        of item: ClipboardItem,
        attachImageCompanions: Bool = true
    )
        async -> (PasteCoordinator.PayloadKind, caretOffset: Int?)?
    {
        let isSnippet = item.isTemplate
        let title = item.metadata.customTitle ?? String(localized: "Snippet")
        let priorClipboard = appState.clipboardBeforeLastItemWrite
        appState.clipboardBeforeLastItemWrite = ""
        let str: String
        let wasRichText: Bool
        switch payload {
        case let .text(raw):
            str = raw
            wasRichText = false
        case let .richText(raw):
            str = raw
            wasRichText = true
        case .nonText:
            if attachImageCompanions {
                await appState.attachSanitizedImageCompanionsIfNeeded(for: item)
            }
            return (payload, nil)
        }
        guard isSnippet, TemplateExpander.containsPlaceholders(str) else {
            return (payload, nil)
        }
        let selectedText = TemplateExpander.referencesSelection(in: str)
            ? await appState.pasteCoordinator.focusRestoration.currentSelectedText()
            : ""
        guard let fills = await resolveFills(for: str, title: title, in: item) else {
            return nil
        }
        let targetApp = appState.pasteCoordinator.focusRestoration.targetName
        guard let expanded = TemplateExpander.expansionWithCaret(
            of: str,
            isSnippet: true,
            fills: fills,
            targetApp: targetApp,
            clipboardProvider: { priorClipboard },
            selectionProvider: { selectedText }
        ) else {
            return (payload, nil)
        }
        let isProtected = item.sensitivityRaw != nil
        if wasRichText, item.type != .code,
           let rich = item.blob?.decryptedRichPayload(),
           let expandedRich = TemplateExpander.expandRichPayload(
               rich,
               fills: fills,
               targetApp: targetApp,
               clipboardProvider: { priorClipboard },
               selectionProvider: { selectedText }
           )
        {
            appState.writeRichText(expanded.text, richPayload: expandedRich, protected: isProtected)
            return (.richText(expanded.text), expanded.charactersAfterCursor)
        }
        appState.writeText(expanded.text, protected: isProtected)
        return (.text(expanded.text), expanded.charactersAfterCursor)
    }

    private func resolveFills(for text: String, title: String, in item: ClipboardItem) async -> SnippetFills? {
        let fields = FillInParser.fields(in: text)
        let remembers = AppDefaults.store.value(for: Setting.rememberFillIns)
        let remembered = remembers && !isContentCoveredNow ? item.metadata.fieldMemory ?? [:] : [:]
        let initial = SnippetFills.initial(for: fields, remembered: remembered)
        guard !fields.isEmpty else { return initial }
        guard let asked = await fillInPrompt.ask(title: title, fields: fields, initial: initial) else {
            Self.pasteLogger.notice("[end] outcome=fill-in-cancelled")
            return nil
        }
        guard !appState.isHistoryLockedNow() else {
            Self.pasteLogger.notice("[end] outcome=locked-while-filling-in")
            showOverlay()
            return nil
        }
        appState.pasteCoordinator.focusRestoration.markHidden()
        if remembers { rememberFillIns(asked, fields: fields, in: item) }
        return asked
    }
}

@MainActor
private extension AppDelegate {
    func rememberFillIns(_ fills: SnippetFills, fields: [SnippetField], in item: ClipboardItem) {
        let id = item.id
        let memory = FillInMemory.remembered(from: fills, fields: fields)
        Task {
            do {
                try await storageService?.rememberFillIns(id: id, memory: memory)
            } catch {
                Self.pasteLogger.error("remembering fill-ins failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }
}

// MARK: - Quick paste / workspace helpers

@MainActor
extension AppDelegate {
    func triggerQuickPasteLast() {
        guard let container = appState.historyContainer else { return }
        guard !appState.isHistoryLockedNow() else { return showOverlay() }
        runPasteTask(.quickPasteLast) { delegate in
            let heldUnrecorded = await delegate.appState.pasteboardWatcher?.boardHoldsUnrecordedCopy ?? false
            guard let item = delegate.fetchPreviousClip(
                from: container, boardHoldsUnrecordedCopy: heldUnrecorded
            ) else {
                Self.pasteLogger.notice("[end] source=quick-paste-last outcome=no-prior-item")
                return nil
            }
            guard let rawPayload = delegate.writeItemForPaste(item) else { return nil }
            delegate.appState.pasteCoordinator.focusRestoration.capture()
            return await delegate.executeExpandedPaste(from: rawPayload, of: item)
        }
    }

    /// Pastes what is on the clipboard now, stripped of formatting. It reads the live pasteboard rather than the
    /// history: the newest history entry may be missing (excluded source) or not what the user just copied.
    func triggerPastePlainText() {
        let (plaintext, keepsProtection) = AppPasteboard.withBoardLock {
            (AppPasteboard.general.string(forType: .string), AppState.isProtected(AppPasteboard.general))
        }
        guard let plaintext, !plaintext.isEmpty else {
            Self.pasteLogger.notice("[end] source=paste-plain-text outcome=no-plain-text-on-clipboard")
            NSSound.beep()
            return
        }
        UsageEvidenceStore().record(.plainTextShortcutPaste)
        runPasteTask(.pastePlainText) { delegate in
            delegate.appState.writeText(plaintext, protected: keepsProtection)
            delegate.appState.pasteCoordinator.focusRestoration.capture()
            return await delegate.appState.pasteCoordinator.executePaste(payload: .text(plaintext))
        }
    }

    /// Pastes an AI answer into the app the person was using. The panel never activated Pesto, so that app is still in
    /// front; the answer leaves the panel first so the keyboard goes back to it. The write goes through the gate (the
    /// watcher must not file the answer as a copy); Copy Result is the button for that.
    func pasteAIResult(_ result: AIResult) {
        guard !appState.isHistoryLockedNow(), result.canPaste else { return }
        appState.aiResult = nil
        aiResultController.hide()
        runPasteTask(.aiResult) { delegate in
            delegate.appState.writeText(result.result, protected: result.isProtected)
            delegate.appState.pasteCoordinator.focusRestoration.captureKeepingTargetWhenPestoIsFront()
            let outcome = await delegate.appState.pasteCoordinator.executePaste(payload: .text(result.result))
            if outcome != .requiresManualPaste, let source = result.sourceItemID {
                await delegate.appState.noteAnswerPasted(from: source)
            }
            return outcome
        }
    }

    func fetchPreviousClip(from container: ModelContainer, boardHoldsUnrecordedCopy: Bool) -> ClipboardItem? {
        let context = ModelContext(container)
        var descriptor = FetchDescriptor<ClipboardItem>(
            sortBy: [
                SortDescriptor(\.timestamp, order: .reverse),
                SortDescriptor(\.sequenceNumber, order: .reverse)
            ]
        )
        descriptor.fetchLimit = 2
        guard let items = try? context.fetch(descriptor),
              let index = QuickPasteLast.index(
                  historyCount: items.count,
                  boardHoldsUnrecordedCopy: boardHoldsUnrecordedCopy
              ) else { return nil }
        return items[index]
    }

    func updateWorkspacePinboard(for bundleID: String?) {
        guard appState.historyContainer != nil else { return }
        appState.showPinnedOnly = false
        appState.selectedCollectionID = workspacePinboardID(for: bundleID)
    }

    func workspacePinboardID(for bundleID: String?) -> UUID? {
        guard let container = appState.historyContainer else { return nil }
        let ctx = ModelContext(container)
        let all = (try? ctx.fetch(FetchDescriptor<Pinboard>())) ?? []
        return CollectionTrigger.collectionID(for: bundleID, in: all)
    }
}

// MARK: - Shared pasteboard helpers (accessible to extensions in other files)

@MainActor
extension AppDelegate {
    @discardableResult
    func writeItemForPaste(_ item: ClipboardItem) -> PasteCoordinator.PayloadKind? {
        appState.writeItem(item, deferTemplatePlaceholders: true)
    }

    /// Direct paste path for AppleScript and URL-scheme triggers.
    ///
    /// Bypasses the overlay state machine entirely — no `isOverlayVisible` assignment, no
    /// `ShelfExit` round-trip. Focus is captured synchronously so the target is locked
    /// in before the async write/execute pipeline begins.
    func executePasteItem(_ item: ClipboardItem) {
        appState.pasteCoordinator.focusRestoration.capture()
        runPasteTask(.scriptOrURLScheme(itemID: item.id)) { delegate in
            guard let rawPayload = delegate.writeItemForPaste(item) else { return nil }
            return await delegate.executeExpandedPaste(from: rawPayload, of: item)
        }
    }
}
