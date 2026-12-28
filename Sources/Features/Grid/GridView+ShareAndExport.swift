// SPDX-License-Identifier: MIT
import AppKit
import OSLog
import PestoCore
import UniformTypeIdentifiers

extension GridView {
    /// Single gate for Mac image export and native Share (ADR 0003, Gate 0): requires unlocked history, unlocked
    /// collection, non-secret (`sensitivityRaw == nil`), non-pending, and non-covered.
    func canExportOrShare(_ item: ClipboardItem) -> Bool {
        !appState.isHistoryLockedNow()
            && !item.isDeleted
            && !appState.isWithheldByCollectionLock(item)
            && item.sensitivityRaw == nil
            && !item.analysisPending
            && (!isPrivacyBlurred || revealedIDs.contains(item.id))
            && (!item.isCoveredByContentFilter(in: nsfwMode) || revealedIDs.contains(item.id))
    }

    /// `⌥ Save Image As…`: closes the non-activating shelf first (matching Collection Export) so `NSSavePanel` receives
    /// key focus cleanly, then re-checks every lock, collection-lock, and concealment invariant after the modal
    /// returns.
    func saveImageAs(_ item: ClipboardItem) {
        guard canExportOrShare(item), item.type == .image, item.blob != nil else { return }
        if !isPinnedHost, appState.isOverlayVisible {
            appState.close(.afterHide { presentSaveImageAsPanel(for: item) })
        } else {
            presentSaveImageAsPanel(for: item)
        }
    }

    private func presentSaveImageAsPanel(for item: ClipboardItem) {
        guard canExportOrShare(item), item.type == .image, let blob = item.blob else { return }
        let chosen = ImageExport.saveFolder(
            chosenPath: AppDefaults.store.value(for: Setting.pictureSaveFolder), downloads: AppPaths.downloadsDirectory
        ) { url in
            var isDirectory: ObjCBool = false
            return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory) && isDirectory.boolValue
                && FileManager.default.isWritableFile(atPath: url.path)
        }
        let ext = ImageExport.fileExtension(forUTI: blob.mimeType)
        let panel = NSSavePanel()
        panel.directoryURL = chosen.folder
        panel.nameFieldStringValue = "\(ImageExport.baseName(title: item.customTitle, date: .now)).\(ext)"
        if let utType = UTType(filenameExtension: ext) {
            panel.allowedContentTypes = [utType]
        }
        panel.canCreateDirectories = true
        NSApp.activate()
        guard panel.runModal() == .OK, let destination = panel.url else { return }
        guard canExportOrShare(item), let data = item.blob?.decryptedData() else {
            Announcer.announce("Couldn’t save the picture")
            return
        }
        do {
            try data.write(to: destination, options: .atomic)
            Announcer.announce("Saved \(destination.lastPathComponent)")
            flashSaved(item.id)
        } catch {
            Self.pasteLogger.error("Save Image As failed: \(error.localizedDescription, privacy: .public)")
            Announcer.announce("Couldn’t save the picture")
        }
    }

    /// Native macOS Share sheet (`NSSharingServicePicker`), strictly gated off on secrets, covered, pending, or locked
    /// clips. Images are handed as a private temp file via `DragFile.write` (zero in-process ImageIO decode, ADR 0019).
    func shareItem(_ item: ClipboardItem, from anchorView: NSView) {
        guard canExportOrShare(item), anchorView.window != nil else { return }
        let payload = sharePayload(for: item)
        guard !payload.isEmpty else { return }
        let picker = NSSharingServicePicker(items: payload)
        picker.show(relativeTo: anchorView.bounds, of: anchorView, preferredEdge: .minY)
    }

    private func sharePayload(for item: ClipboardItem) -> [Any] {
        switch item.type {
        case .text, .code, .color:
            let text = item.byteSize <= TextEditPolicy.maxEditableBytes
                ? (ClipText.full(of: item) ?? item.displayPreviewText)
                : item.displayPreviewText
            return text.isEmpty ? [] : [text]
        case .url:
            if case let .openInBrowser(url) = LinkOpenPolicy.action(for: item.displayPreviewText) {
                return [url]
            }
            return item.displayPreviewText.isEmpty ? [] : [item.displayPreviewText]
        case .image:
            guard let blob = item.blob, let data = blob.decryptedData() else { return [] }
            let ext = DragFile.fileExtension(for: .image, mimeType: blob.mimeType)
            let name = DragFile.fileName(title: item.customTitle, date: item.timestamp, fileExtension: ext)
            guard let url = DragFile.write(data, named: name) else { return [] }
            return [url]
        case .file:
            return FileClip.revealable(inText: item.displayPreviewText) {
                FileManager.default.fileExists(atPath: $0.path)
            }
        }
    }
}
