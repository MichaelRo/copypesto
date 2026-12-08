// SPDX-License-Identifier: MIT
import os
import PestoCore
import UIKit
import UniformTypeIdentifiers

/// The keyboard's one reader of the clipboard (ADR 0104). While the keyboard is open with Full Access it looks at the
/// change count and the types of a new copy, which iOS gives without asking, and lets `KeyboardCapture` decide:
/// offer Apple's Paste button, save at once (only when the person chose Automatically), or leave it alone. What it
/// saves is sealed into the app's inbox, as the share sheet's items are; it never opens the store or the history key.
@MainActor
final class KeyboardClipboardCapture {
    enum Outcome: Equatable {
        case saved(KeyboardAddition?)
        /// Pesto has not opened on this device yet, so there is no inbox key to seal to.
        case needsPesto
        case full
        case notSaved
    }

    private static let logger = Logger(subsystem: AppIdentity.logSubsystem, category: "KeyboardCapture")
    private var timer: Timer?
    private var handledChange = 0
    private var settings = KeyboardCaptureSettings.off
    /// Whether the copy the Paste button stands for came from another device; its providers may not say so.
    private var offeredIsRemote = false
    /// Whether a copy is waiting for the Paste button.
    var offers: (Bool) -> Void = { _ in }
    var finished: (Outcome) -> Void = { _ in }

    /// Opens with any supported copy already on the clipboard offered for Save, and watches for new copies while open.
    func start(settings: KeyboardCaptureSettings) {
        if timer != nil, settings == self.settings { return }
        self.settings = settings
        let board = AppPasteboard.general
        handledChange = board.changeCount
        timer?.invalidate()
        timer = nil
        let types = board.types
        if settings.mode != .off, KeyboardCapture.keeps(types: types, keepsRemoteCopies: settings.keepsRemoteCopies) {
            offeredIsRemote = KeyboardCapture.isFromAnotherDevice(types: types)
            offers(true)
        } else {
            offers(false)
        }
        guard settings.mode != .off else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        offers(false)
    }

    /// What the Paste button handed over, after the person tapped it.
    func save(tapped providers: [NSItemProvider]) {
        offers(false)
        let types = providers.flatMap(\.registeredTypeIdentifiers)
        let isRemote = offeredIsRemote || KeyboardCapture.isFromAnotherDevice(types: types)
        guard KeyboardCapture.keeps(types: types, keepsRemoteCopies: settings.keepsRemoteCopies),
              settings.keepsRemoteCopies || !isRemote else
        {
            finished(.notSaved)
            return
        }
        Task { await save(providers, isRemote: isRemote) }
    }

    private func poll() {
        let board = AppPasteboard.general
        let count = board.changeCount
        guard count != handledChange else { return }
        let types = board.types
        let action = KeyboardCapture.decide(
            settings: settings, types: types, changeCount: count, handledChangeCount: handledChange
        )
        handledChange = count
        let isRemote = KeyboardCapture.isFromAnotherDevice(types: types)
        switch action {
        case .nothing:
            offers(false)
        case .offer:
            offeredIsRemote = isRemote
            offers(true)
        case .save:
            offeredIsRemote = isRemote
            offers(true)
            let providers = board.itemProviders
            // Denied at iOS's prompt, the read gives nothing: the Paste button remains available without asking.
            guard !providers.isEmpty else { return }
            Task { await save(providers, isRemote: isRemote) }
        }
    }

    /// The text the person selected in the app and chose to save (ADR 0105). It never goes through the clipboard, so
    /// it arrives in Pesto as a share does.
    func save(selection text: String) {
        guard let item = InboxItem.text(text) else {
            finished(.notSaved)
            return
        }
        deposit(item, isRemote: false)
    }

    private func save(_ providers: [NSItemProvider], isRemote: Bool) async {
        do {
            guard let item = try await InboxItemReader.item(from: providers, budget: .keyboard) else {
                finished(.notSaved)
                return
            }
            deposit(item.from(.clipboard(isRemote: isRemote)), isRemote: isRemote)
        } catch {
            Self.logger.error("Reading a copy failed: \(String(describing: error), privacy: .public)")
            finished(.notSaved)
        }
    }

    private func deposit(_ item: InboxItem, isRemote: Bool) {
        do {
            guard let inbox = SharedInbox.current else {
                finished(.notSaved)
                return
            }
            let file = try inbox.deposit(item).lastPathComponent
            offers(false)
            finished(.saved(Self.addition(for: item, isRemote: isRemote, inboxFile: file)))
        } catch InboxError.noKey {
            finished(.needsPesto)
        } catch InboxError.full {
            finished(.full)
        } catch {
            Self.logger.error("Saving to the inbox failed: \(String(describing: error), privacy: .public)")
            finished(.notSaved)
        }
    }

    /// The card the keyboard shows until Pesto has the clip: the text, or a thumbnail as the set carries one.
    private static func addition(for item: InboxItem, isRemote: Bool, inboxFile: String) -> KeyboardAddition? {
        if let text = item.text {
            return KeyboardAddition.text(text, isRemote: isRemote, date: item.createdAt, inboxFile: inboxFile)
        }
        let thumbnail = ImageDownsampler.snapshotThumbnail(
            from: item.payload, maxPixel: QuickInsertPolicy.thumbnailMaxPixel,
            maxBytes: QuickInsertPolicy.maxThumbnailBytes, keepsTransparency: false
        )
        return thumbnail.flatMap {
            KeyboardAddition.picture(
                thumbnail: $0, isRemote: isRemote, date: item.createdAt, inboxFile: inboxFile,
                isAnimated: item.typeIdentifier == UTType.gif.identifier
            )
        }
    }
}
