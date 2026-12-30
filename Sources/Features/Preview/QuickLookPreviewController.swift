// SPDX-License-Identifier: MIT
@preconcurrency import AppKit
import PestoCore
@preconcurrency import Quartz
import SwiftData

/// Presents a system Quick Look panel for a `ClipboardItem`.
///
/// Decrypts the blob (if any) into a typed temp file, then delegates the panel
/// to that URL. Text items are written as `.txt`, images as the original MIME type.
/// The temp file lives for the duration of the panel session and is cleaned up on close.
@MainActor
final class QuickLookPreviewController: NSObject, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    private var tempURL: URL?
    private var fileURLs: [URL] = []
    private weak var panel: QLPreviewPanel?
    private(set) var isOpen = false
    private var prepareGeneration = 0
    private var prepareTask: Task<Void, Never>?
    var onStateChanged: (@MainActor (Bool) -> Void)?
    var onClose: (@MainActor () -> Void)?

    func toggle(item: ClipboardItem) {
        if isOpen {
            close()
        } else {
            show(item: item)
        }
    }

    func toggle(
        item: ClipboardItem,
        container: ModelContainer?,
        allowsRevealedNSFW: Bool = false,
        isAllowed: @escaping @MainActor () -> Bool
    ) {
        if isOpen {
            close()
        } else {
            show(
                item: item,
                container: container,
                allowsRevealedNSFW: allowsRevealedNSFW,
                isAllowed: isAllowed
            )
        }
    }

    func show(item: ClipboardItem) {
        cancelPendingPreparation()
        let wasOpen = isOpen
        isOpen = true
        if !wasOpen { onStateChanged?(true) }
        guard prepareFile(for: item) != nil else {
            isOpen = wasOpen
            if !wasOpen { onStateChanged?(false) }
            return
        }
        presentPanel()
    }

    /// Prepares the Quick Look payload off the main thread (Phase-A read-lock + detached copy → Phase-B decrypt + temp
    /// file write) so 50 MB blobs never stall the UI, re-verifying lock/cover state and generation before presenting.
    func show(
        item: ClipboardItem,
        container: ModelContainer?,
        allowsRevealedNSFW: Bool = false,
        isAllowed: @escaping @MainActor () -> Bool
    ) {
        guard let container, item.type != .file else {
            show(item: item)
            return
        }
        cancelPendingPreparation()
        prepareGeneration &+= 1
        let generation = prepareGeneration
        let itemID = item.id
        let fallbackPreview = item.displayPreviewText
        let wasOpen = isOpen
        isOpen = true
        if !wasOpen { onStateChanged?(true) }

        prepareTask = Task { [weak self] in
            let worker = Task.detached(priority: .userInitiated) {
                Self.prepareTempFileOffMain(
                    itemID: itemID,
                    fallbackPreview: fallbackPreview,
                    allowsRevealedNSFW: allowsRevealedNSFW,
                    in: container
                )
            }
            let preparedURL = await withTaskCancellationHandler {
                await worker.value
            } onCancel: {
                worker.cancel()
            }
            guard let self else {
                Self.removeTempFileDirectory(preparedURL)
                return
            }
            defer {
                if self.prepareGeneration == generation {
                    self.prepareTask = nil
                }
            }
            guard !Task.isCancelled, self.prepareGeneration == generation, self.isOpen, isAllowed() else {
                Self.removeTempFileDirectory(preparedURL)
                if self.prepareGeneration == generation, !isAllowed() {
                    self.close()
                }
                return
            }
            guard let preparedURL else {
                if wasOpen {
                    self.close()
                } else {
                    self.isOpen = false
                    self.onStateChanged?(false)
                }
                return
            }
            self.cleanup()
            self.tempURL = preparedURL
            self.presentPanel()
        }
    }

    private func cancelPendingPreparation() {
        prepareGeneration &+= 1
        prepareTask?.cancel()
        prepareTask = nil
    }

    private func presentPanel() {
        let panel = QLPreviewPanel.shared()
        self.panel = panel
        panel?.dataSource = self
        panel?.delegate = self
        panel?.reloadData()
        // Pesto is not the active app while its shelf is open, so a key preview would hear nothing: the keys would go
        // to the app behind it. The shelf or floating window keeps them, and closes the preview on Esc, Space and ⌘Y.
        let host = NSApp.keyWindow.flatMap { $0 is QLPreviewPanel ? nil : $0 }
        let maxManagedLevel = NSWindow.Level.statusBar.rawValue + 1
        let visibleLevels = NSApp.windows
            .filter { $0.isVisible && !($0 is QLPreviewPanel) && $0.level.rawValue <= maxManagedLevel }
            .map(\.level)
        let targetLevel = Self.previewLevel(hostLevel: host?.level, visibleWindowLevels: visibleLevels)
        panel?.level = targetLevel
        panel?.orderFrontRegardless()
        // AppKit's `QLPreviewPanel` resets its window level during `orderFrontRegardless()` on macOS 15–27;
        // re-assert `targetLevel` after ordering front so Quick Look stays above Clip Window.
        panel?.level = targetLevel
        host?.makeKey()
        fitToDisplay(panel)
    }

    /// Places the Quick Look panel strictly above the shelf, floating window, and any visible Clip or New Clip window
    /// (even when `host` is nil because the floating window was not key or the preview updated while itself key).
    static func previewLevel(
        hostLevel: NSWindow.Level?,
        visibleWindowLevels: [NSWindow.Level]
    )
    -> NSWindow.Level {
        let base = max(NSWindow.Level.floating.rawValue, hostLevel?.rawValue ?? NSWindow.Level.floating.rawValue)
        let highest = visibleWindowLevels.map(\.rawValue).max() ?? base
        return NSWindow.Level(rawValue: max(base, highest) + 1)
    }

    /// Closes the preview when a close key (`Esc`, `Space`, `⌘Y`) arrives on the Quick Look panel itself, even if
    /// `QLPreviewPanel` swallowed `⌘Y` as a key equivalent instead of forwarding it to `previewPanel(_:handle:)`.
    func handlePanelKey(_ event: NSEvent) -> Bool {
        reconcileWithPanel()
        guard isOpen, event.window === panel, Self.closesPreview(event) else { return false }
        close()
        return true
    }

    /// The panel can leave without the will-close notification reaching this controller (its own Esc, or macOS
    /// handing the panel to another responder). A flag left on would reopen a preview at every arrow key, so the
    /// shelf asks before it relies on it.
    func reconcileWithPanel() {
        guard isOpen, prepareTask == nil else { return }
        let visible = QLPreviewPanel.sharedPreviewPanelExists() && (panel?.isVisible ?? false)
        guard !visible else { return }
        markClosed()
    }

    private func markClosed() {
        cancelPendingPreparation()
        let wasOpen = isOpen
        isOpen = false
        cleanup()
        if wasOpen {
            onStateChanged?(false)
            onClose?()
        }
    }

    private func fitToDisplay(_ panel: QLPreviewPanel?) {
        guard let panel, let visible = TargetScreen.current()?.visibleFrame else { return }
        panel.setFrame(QuickLookPanelSizing.frame(preferred: panel.frame.size, in: visible), display: true)
    }

    /// Closes the panel if it is showing this controller's clip and removes the decrypted file. The shelf calls it when
    /// it hides and when the history locks, so a decrypted clip does not stay on screen or in the temp folder.
    func close() {
        cancelPendingPreparation()
        let wasOpen = isOpen
        isOpen = false
        if let panel, panel.dataSource === self {
            panel.orderOut(nil)
            panel.dataSource = nil
            panel.delegate = nil
        }
        cleanup()
        if wasOpen {
            onStateChanged?(false)
            onClose?()
        }
    }

    /// Writes the decrypted file the panel will show, or references the existing disk URLs if the clip is a file. Any
    /// file
    /// from an earlier preview is removed first, so at most one decrypted clip is on disk at a time.
    func prepareFile(for item: ClipboardItem) -> URL? {
        cleanup()
        if item.type == .file {
            let urls = FileClip.urls(from: item.displayPreviewText)
            let existing = urls.filter { FileManager.default.fileExists(atPath: $0.path) }
            if !existing.isEmpty {
                fileURLs = existing
                return existing.first
            }
        }
        tempURL = buildTempFile(for: item)
        return tempURL
    }

    // MARK: - QLPreviewPanelDataSource

    // swiftlint:disable implicitly_unwrapped_optional

    nonisolated func numberOfPreviewItems(in _: QLPreviewPanel!) -> Int {
        MainActor.assumeIsolated {
            fileURLs.isEmpty ? 1 : fileURLs.count
        }
    }

    nonisolated func previewPanel(_: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        MainActor.assumeIsolated {
            if !fileURLs.isEmpty, fileURLs.indices.contains(index) {
                return fileURLs[index] as (any QLPreviewItem)
            }
            return (tempURL as (any QLPreviewItem)?) ?? NSURL()
        }
    }

    // MARK: - QLPreviewPanelDelegate

    /// `QLPreviewPanelDelegate` has no "did close" callback; it inherits `NSWindowDelegate`, whose will-close is the
    /// one the panel really sends. (A `previewPanelDidClose` here was never called, and decrypted clips stayed in
    /// $TMPDIR.)
    nonisolated func windowWillClose(_: Notification) {
        MainActor.assumeIsolated { markClosed() }
    }

    nonisolated func previewPanel(_: QLPreviewPanel!, handle event: NSEvent!) -> Bool {
        guard event.type == .keyDown, Self.closesPreview(event) else { return false }
        MainActor.assumeIsolated { close() }
        return true
    }

    // swiftlint:enable implicitly_unwrapped_optional

    /// The keys that close a preview the person clicked into, the same as with the shelf in front: Esc, Space and ⌘Y.
    nonisolated static func closesPreview(_ event: NSEvent) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .control, .option, .shift])
        if flags.isEmpty { return event.keyCode == 53 || event.keyCode == 49 }
        guard flags == .command else { return false }
        return ShelfCommand.resolve(
            characters: event.charactersIgnoringModifiers, keyCode: event.keyCode, shift: false, option: false,
            typedCharacters: event.characters
        ) == .quickLook
    }

    /// The decrypted preview folders, Finder drag folders, and leftover import folders are removed when no longer
    /// needed; a crash or force-quit leaves them behind, so launch (and lock/clear when idle) removes any that remain.
    /// The shared temp folder is swept only by the app itself: a test run would take the files of a Pesto in use.
    nonisolated static func sweepStaleTempFiles(in directory: URL? = nil, includeImportFolders: Bool? = nil) {
        guard directory != nil || LaunchMode.current == .normal else { return }
        PestoTempFolders.sweep(
            in: directory ?? FileManager.default.temporaryDirectory, includeImportFolders: includeImportFolders
        )
    }

    // MARK: - Private

    private nonisolated static func prepareTempFileOffMain(
        itemID: UUID,
        fallbackPreview: String,
        allowsRevealedNSFW: Bool,
        in container: ModelContainer
    )
    -> URL? {
        struct SealedDTO {
            let ciphertext: Data
            let nonce: Data
            let aad: Data?
            let mimeType: String
        }
        enum FetchOutcome {
            case blob(SealedDTO)
            case noBlob
            case denied
        }
        let outcome: FetchOutcome = StoreMutationGate.withReadLock(for: container) {
            autoreleasepool { () -> FetchOutcome in
                let context = ModelContext(container)
                var descriptor = FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.id == itemID })
                descriptor.fetchLimit = 1
                descriptor.relationshipKeyPathsForPrefetching = [\.blob]
                guard let clip = (try? context.fetch(descriptor))?.first,
                      clip.sensitivityRaw == nil,
                      !clip.analysisPending,
                      allowsRevealedNSFW || !clip.isNSFW else { return .denied }
                guard let blob = clip.blob else { return .noBlob }
                guard !blob.aadBound || blob.item != nil else { return .denied }
                return .blob(SealedDTO(
                    ciphertext: StoreMutationGate.copyDetached(blob.encryptedData),
                    nonce: StoreMutationGate.copyDetached(blob.nonceData),
                    aad: blob.associatedData,
                    mimeType: blob.mimeType
                ))
            }
        }
        guard !Task.isCancelled else { return nil }
        switch outcome {
        case .denied:
            return nil
        case let .blob(dto):
            let envelope = BlobEncryption.EncryptedEnvelope(ciphertext: dto.ciphertext, nonce: dto.nonce)
            guard let plain = try? BlobEncryption().decrypt(envelope, associatedData: dto.aad),
                  !Task.isCancelled else { return nil }
            let ext = QuickLookFileExtension.forTypeIdentifier(dto.mimeType)
            return writeTempPreviewFile(data: plain, filename: "preview.\(ext)")
        case .noBlob:
            return writeTempPreviewFile(data: Data(fallbackPreview.utf8), filename: "preview.txt")
        }
    }

    private nonisolated static func writeTempPreviewFile(data: Data, filename: String) -> URL? {
        guard !Task.isCancelled else { return nil }
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(PestoTempFolders.quickLookPrefix)\(UUID().uuidString)", isDirectory: true)
        guard (try? FileManager.default.createDirectory(
            at: tmp, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
        )) != nil else { return nil }
        let url = tmp.appendingPathComponent(filename)
        guard (try? PrivateFile.write(data, to: url)) != nil else {
            try? FileManager.default.removeItem(at: tmp)
            return nil
        }
        if Task.isCancelled {
            try? FileManager.default.removeItem(at: tmp)
            return nil
        }
        return url
    }

    private nonisolated static func removeTempFileDirectory(_ url: URL?) {
        guard let url else { return }
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
    }

    private func buildTempFile(for item: ClipboardItem) -> URL? {
        let tmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("\(PestoTempFolders.quickLookPrefix)\(UUID().uuidString)", isDirectory: true)
        guard (try? FileManager.default.createDirectory(
            at: tmp, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700]
        )) != nil else { return nil }

        if let blob = item.blob,
           let plain = blob.decryptedData()
        {
            let ext = QuickLookFileExtension.forTypeIdentifier(blob.mimeType)
            let url = tmp.appendingPathComponent("preview.\(ext)")
            guard (try? PrivateFile.write(plain, to: url)) != nil else {
                try? FileManager.default.removeItem(at: tmp)
                return nil
            }
            return url
        }

        // Fallback: plain-text preview.
        let url = tmp.appendingPathComponent("preview.txt")
        guard (try? PrivateFile.write(Data(item.displayPreviewText.utf8), to: url)) != nil else {
            try? FileManager.default.removeItem(at: tmp)
            return nil
        }
        return url
    }

    private func cleanup() {
        fileURLs = []
        guard let url = tempURL else { return }
        let dir = url.deletingLastPathComponent()
        try? FileManager.default.removeItem(at: dir)
        tempURL = nil
    }
}
