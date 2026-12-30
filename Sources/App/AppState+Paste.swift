// SPDX-License-Identifier: MIT
import AppKit
import os
import PestoCore
import SwiftData

private let pasteLogger = Logger(subsystem: AppIdentity.logSubsystem, category: "Paste")

extension AppState {
    static func beginWrite(on pb: NSPasteboard, protected: Bool) {
        PasteboardProtection.beginWrite(on: pb, protected: protected)
    }

    static func isProtected(_ pb: NSPasteboard) -> Bool {
        AppPasteboard.withBoardLock {
            PasteboardProtection.isProtected(types: (pb.types ?? []).map(\.rawValue))
        }
    }

    /// A paste from the shelf or the quick menu counts, and moves the clip to the front of the history.
    func notePasted(_ item: ClipboardItem, in context: ModelContext) {
        item.notePasted(at: Date())
        attempt("Couldn’t save the change") { try context.saveOrRollback() }
    }

    /// The shelf's paste: the same record as `notePasted`, written by the storage actor so the main thread does not
    /// wait
    /// for a save between the key press and the paste. Without a storage service (a test, a first run) it is written
    /// here.
    func notePastedInBackground(_ item: ClipboardItem, in context: ModelContext, plainText: Bool = false) {
        noteShelfPasteHabits(item, plainText: plainText)
        shelfSuggestionDwellTask?.cancel()
        shelfSuggestionDwellTask = nil
        shelfPasteTally[item.id, default: 0] += 1
        guard let service = storageService else { return notePasted(item, in: context) }
        let id = item.id
        Task {
            await attempt("Couldn\u{2019}t save the change") { _ = try await service.notePasted(id: id) }
        }
    }

    /// A copy from the shelf is a use of the clip too, so it moves to the front like a paste does. It is not counted as
    /// a paste: the person pastes it later, in an app, without Pesto.
    func noteCopied(_ item: ClipboardItem, in context: ModelContext) {
        item.bringToFront(at: Date())
        attempt("Couldn’t save the change") { try context.saveOrRollback() }
    }

    /// Moves a multi-selection to the front of history in selection order (first selected newest, 1 ms apart), running
    /// off the main thread when a storage actor is available so large Select All copies never stall the UI.
    func noteCopiedBatch(_ items: [ClipboardItem], in context: ModelContext) {
        guard !items.isEmpty else { return }
        let baseDate = Date()
        guard let service = storageService else {
            for (index, item) in items.enumerated() {
                item.bringToFront(at: baseDate.addingTimeInterval(-0.001 * Double(index)))
            }
            attempt("Couldn’t save the change") { try context.saveOrRollback() }
            return
        }
        let ids = items.map(\.id)
        Task {
            await attempt("Couldn\u{2019}t save the change") {
                try await StorageWork.offMain {
                    try await service.noteUsedBatch(ids: ids, countPaste: false, baseDate: baseDate)
                }
            }
        }
    }

    /// Records a multi-clip paste in selection order (first selected newest, 1 ms apart) off the main thread when a
    /// storage actor is running, or synchronously in tests.
    func notePastedBatchInBackground(_ items: [ClipboardItem], in context: ModelContext) {
        guard !items.isEmpty else { return }
        for item in items {
            shelfPasteTally[item.id, default: 0] += 1
        }
        guard let service = storageService else {
            let baseDate = Date()
            for (index, item) in items.enumerated() {
                item.notePasted(at: baseDate.addingTimeInterval(-0.001 * Double(index)))
            }
            attempt("Couldn’t save the change") { try context.saveOrRollback() }
            return
        }
        let ids = items.map(\.id)
        let baseDate = Date()
        Task {
            await attempt("Couldn\u{2019}t save the change") {
                try await StorageWork.offMain {
                    try await service.noteUsedBatch(ids: ids, countPaste: true, baseDate: baseDate)
                }
            }
        }
    }

    /// An AI answer made from this clip was pasted: the clip moves to the front, as a paste of the clip itself does.
    /// Not noted when the person still has to press ⌘V, because nothing was pasted yet.
    func noteAnswerPasted(from itemID: UUID) async {
        await attempt("Couldn\u{2019}t move the clip to the front") {
            _ = try await storageService?.notePasted(id: itemID)
        }
    }

    /// Takes a pasted secret off the pasteboard after `secretClearDelay`, unless something else was copied meanwhile.
    /// Password managers do the same; without it the secret stays for any app, or any clipboard manager that ignores
    /// the concealed marker, to read until the next copy.
    func scheduleSecretClear() {
        secretClearTask?.cancel()
        let expected = AppPasteboard.withBoardLock { AppPasteboard.general.changeCount }
        secretClearTask = Task { [weak self] in
            guard let self else { return }
            try? await Task.sleep(for: secretClearDelay)
            let currentCount = AppPasteboard.withBoardLock { AppPasteboard.general.changeCount }
            guard !Task.isCancelled, currentCount == expected else { return }
            writeToPasteboard { $0.clearContents() }
            if let current = self.activeStack?.current, current.isProtected {
                self.cancelActiveStack?()
            }
        }
    }

    /// Writes text that came from a clip (or from the live clipboard) back to the pasteboard, keeping the protection
    /// the source had.
    func writeText(_ text: String, protected: Bool) {
        writeToPasteboard { pb in
            Self.beginWrite(on: pb, protected: protected)
            pb.setString(text, forType: .string)
        }
        if protected { scheduleSecretClear() }
    }

    func writeRichText(_ text: String, richPayload: RichTextPayload, protected: Bool) {
        writeToPasteboard { pb in
            Self.beginWrite(on: pb, protected: protected)
            richPayload.write(to: pb)
            pb.setString(text, forType: .string)
        }
        if protected { scheduleSecretClear() }
    }

    /// Copy Result in the AI panel. An answer made from a shown secret is written protected, like a paste of it; an
    /// ordinary one goes through the write gate and into history directly so it never races the watcher.
    func copyAIResult(_ result: AIResult) {
        guard !isHistoryLockedNow() else { return }
        if result.isProtected {
            writeText(result.result, protected: true)
        } else {
            writeText(result.result, protected: false)
            guard let service = storageService else { return }
            let capture = PasteboardCapture.text(result.result, frontmostBundleID: AppIdentity.bundleID)
            Task { @MainActor in
                do {
                    try await service.ingest(capture)
                } catch {
                    pasteLogger
                        .error("Saving AI result to history failed: \(error.localizedDescription, privacy: .public)")
                    self.showUserMessage(String(localized: "Couldn\u{2019}t save the answer to history."))
                }
                if self.historyStore?.fetchCount == 0 {
                    self.historyStore?.refresh()
                } else {
                    self.historyStore?.catchUpIfNeeded()
                }
            }
        }
    }

    /// Copy Recognized Text (ADR 0009): an ordinary copy, off the write gate, so the watcher records the text as a
    /// clip of its own. The picture is not a use and stays where it is. A text that cannot be read is said so, never
    /// replaced by the preview.
    @discardableResult
    func copyRecognizedText(of item: ClipboardItem, store: RecognizedTextStore = RecognizedTextStore()) -> Bool {
        guard !isHistoryLockedNow(), !isWithheldByCollectionLock(item),
              let text = RecognizedText.text(of: item, store: store) else
        {
            showUserMessage("Couldn’t read the text in this picture.")
            return false
        }
        writeRecognizedText(text)
        return true
    }

    func writeRecognizedText(_ text: String) {
        let board = AppPasteboard.general
        AppPasteboard.withBoardLock {
            Self.beginWrite(on: board, protected: false)
            board.setString(text, forType: .string)
        }
    }

    /// Writes an image back to the pasteboard through the write gate, keeping the protection the source had.
    func writeImage(_ image: NSImage, protected: Bool) {
        writeToPasteboard { pb in
            Self.beginWrite(on: pb, protected: protected)
            pb.writeObjects([image])
        }
        if protected { scheduleSecretClear() }
    }

    /// Writes the next clip of a paste stack. A secret is marked and, like every other paste of one, taken off the
    /// pasteboard again after `secretClearDelay`; a stack writes each clip as the one before is read, so the timer
    /// restarts with every secret and the last one is cleared too.
    func writeStackItem(_ item: PasteStack.Item) {
        guard !isHistoryLockedNow() else { return }
        writeToPasteboard { pb in
            Self.beginWrite(on: pb, protected: item.isProtected)
            if let data = item.pasteboardData, let typeStr = item.pasteboardType {
                item.richPayload?.write(to: pb)
                pb.setData(data, forType: NSPasteboard.PasteboardType(typeStr))
                if let plain = PasteFlavors.plainText(forStoredType: typeStr, data: data) {
                    pb.setString(plain, forType: .string)
                }
            } else {
                pb.setString(item.textToWrite, forType: .string)
            }
        }
        if item.isProtected { scheduleSecretClear() }
    }

    /// Copies a backup recovery key, concealed and cleared like a pasted secret.
    func copyRecoveryKey(_ key: String) {
        writeText(key, protected: true)
    }

    /// Writes the item to the pasteboard through the own-write gate and returns the payload the paste
    /// coordinator should use for its text tier. Returns nil, writing nothing, when the history is locked or the
    /// clip's saved data will not open (the person is told): the preview stands in only for a clip that never had
    /// data, such as a colour.
    @discardableResult
    func writeItem(_ item: ClipboardItem, deferTemplatePlaceholders: Bool = false) -> PasteCoordinator.PayloadKind? {
        // Every route that puts a clip on the board ends here, so the lock is checked here as well as by the callers:
        // copy-only taps, number shortcuts and the context menu would otherwise skip it.
        guard !isHistoryLockedNow(), !isWithheldByCollectionLock(item) else { return nil }
        let writing = PerfSignposts.paste.begin("writeItem")
        defer { writing.end() }
        let fileURLs = item.type == .file ? FileClip.urls(from: item.displayPreviewText) : []
        if FileClip.isGone(fileURLs) {
            attempt("Couldn’t paste this clip. Its files were moved or deleted.") { throw UnreadableClip() }
            if !isOverlayVisible { showToast?(.filesGone) }
            return nil
        }
        let plaintext = item.blob.map { $0.decryptedData() }
        if fileURLs.isEmpty, let readable = plaintext, readable == nil {
            attempt("Couldn’t paste this clip. Its saved data will not open.") { throw UnreadableClip() }
            return nil
        }
        let richPayload = (item.type == .text || item.type == .code) ? item.blob?.decryptedRichPayload() : nil
        let data = plaintext.flatMap(\.self)
        clipboardBeforeLastItemWrite = ""
        pendingImageCompanion = nil
        if Self.needsLiveClipboard(item, data: data) {
            clipboardBeforeLastItemWrite = AppPasteboard.withBoardLock {
                AppPasteboard.general.string(forType: .string) ?? ""
            }
        }
        if deferTemplatePlaceholders,
           item.type == .image,
           !MediaDecoding.current.decodesInProcess,
           let mimeType = item.blob?.mimeType,
           PasteFlavors.needsCompanionImageFlavor(forStoredType: mimeType),
           let data
        {
            pendingImageCompanion = PendingImageCompanion(itemID: item.id, mimeType: mimeType, data: data)
        }
        if deferTemplatePlaceholders,
           let deferred = ClipPasteboardWriter.deferredTemplatePayload(
               for: item, fileURLs: fileURLs, data: data, richPayload: richPayload
           )
        {
            return deferred
        }
        defer { if item.sensitivityRaw != nil { scheduleSecretClear() } }
        return writeToPasteboard { pb in
            Self.beginWrite(on: pb, protected: item.sensitivityRaw != nil)
            return ClipPasteboardWriter.fill(pb, with: item, fileURLs: fileURLs, data: data, richPayload: richPayload)
        }
    }

    /// Writes `item` to a private temporary file and puts that file's URL on the pasteboard so the target app
    /// receives a file attachment instead of text or raw image data. Never runs for secrets, `.file` clips or locked
    /// histories, and fails closed when stored bytes cannot be read.
    @discardableResult
    func writeAsFile(_ item: ClipboardItem) -> PasteCoordinator.PayloadKind? {
        guard !isHistoryLockedNow(), !isWithheldByCollectionLock(item),
              item.sensitivityRaw == nil, item.type != .file else { return nil }
        let plaintext = item.blob.map { $0.decryptedData() }
        if let readable = plaintext, readable == nil {
            attempt("Couldn\u{2019}t prepare this clip as a file.") { throw UnreadableClip() }
            return nil
        }
        let fileData: Data
        let fileExtension = DragFile.fileExtension(for: item.type, mimeType: item.blob?.mimeType)
        if item.type == .image {
            guard let data = plaintext.flatMap(\.self) else {
                attempt("Couldn\u{2019}t prepare this clip as a file.") { throw UnreadableClip() }
                return nil
            }
            fileData = data
        } else if let blob = item.blob, let data = plaintext.flatMap(\.self) {
            guard let text = PasteFlavors.plainText(forStoredType: blob.mimeType, data: data)
                ?? String(data: data, encoding: .utf8) else
            {
                attempt("Couldn\u{2019}t prepare this clip as a file.") { throw UnreadableClip() }
                return nil
            }
            fileData = Data(text.utf8)
        } else if item.type == .color {
            fileData = Data(item.displayPreviewText.utf8)
        } else {
            attempt("Couldn\u{2019}t prepare this clip as a file.") { throw UnreadableClip() }
            return nil
        }
        let fileName = DragFile.fileName(title: item.customTitle, date: item.timestamp, fileExtension: fileExtension)
        guard let fileURL = DragFile.write(fileData, named: fileName) else {
            attempt("Couldn\u{2019}t prepare this clip as a file.") { throw UnreadableClip() }
            return nil
        }
        clipboardBeforeLastItemWrite = ""
        pendingImageCompanion = nil
        return writeToPasteboard { pb in
            Self.beginWrite(on: pb, protected: false)
            pb.writeObjects([fileURL as NSURL])
            return .nonText
        }
    }

    /// Only a snippet whose text holds `{{clipboard}}` reads the board before it is overwritten; any other paste keeps
    /// nothing of what was on it (P-03).
    private static func needsLiveClipboard(_ item: ClipboardItem, data: Data?) -> Bool {
        guard item.isTemplate, let data, let text = String(data: data, encoding: .utf8) else { return false }
        return TemplateExpander.referencesClipboard(in: text)
    }

    private struct UnreadableClip: Error {}

    var asShelfActions: ShelfActionDispatcher {
        ShelfActionDispatcher(
            writeItem: { [weak self] item in self?.writeItem(item, deferTemplatePlaceholders: true) },
            writeText: { [weak self] text, protected in self?.writeText(text, protected: protected) },
            authenticateInShelf: { [weak self] reason, auth, embedded, grace in
                guard let self else { return false }
                return await self.authenticateInShelf(
                    reason: reason, authenticator: auth, embeddedAvailable: embedded, grace: grace
                )
            },
            performBiometricUnlock: { [weak self] in
                await self?.performBiometricUnlock()
            },
            finishShelfAuthentication: { [weak self] success in
                self?.finishShelfAuthentication(success: success)
            },
            checkForUpdates: { [weak self] in
                self?.checkForUpdates?()
            },
            showWelcome: { [weak self] in
                self?.showWelcome?()
            },
            refreshAuthentication: { [weak self] in
                await self?.refreshAuthenticationAvailability()
            }
        )
    }
}
