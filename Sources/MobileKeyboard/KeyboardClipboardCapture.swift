// SPDX-License-Identifier: MIT
import os
import PestoCore
import UIKit
import UniformTypeIdentifiers

/// The keyboard's one reader of the clipboard (ADR 0104). While the keyboard is open with Full Access it looks at the
/// change count and the types of a new copy, which iOS gives without asking, and lets `KeyboardCapture` decide: save
/// it at once (only when the person chose Automatically) or leave it alone. What it saves is sealed into the app's
/// inbox, as the share sheet's items are; it never opens the store or the history key.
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
    var finished: (Outcome) -> Void = { _ in }

    /// Watches for new copies while open; a copy already on the clipboard when it opens is left alone.
    func start(settings: KeyboardCaptureSettings) {
        if timer != nil, settings == self.settings { return }
        self.settings = settings
        handledChange = AppPasteboard.general.changeCount
        timer?.invalidate()
        timer = nil
        guard settings.mode == .automatic else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.poll() }
        }
    }

    func stop() {
        timer?.invalidate()
        timer = nil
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
        guard action == .save else { return }
        let providers = board.itemProviders
        // Denied at iOS's prompt, the read gives nothing, and the copy is left alone.
        guard !providers.isEmpty else { return }
        Task { await save(providers, isRemote: isRemote) }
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
            if item.text != nil {
                finished(.saved(Self.addition(for: item, isRemote: isRemote, inboxFile: file)))
            } else {
                Task.detached(priority: .userInitiated) {
                    let addition = Self.addition(for: item, isRemote: isRemote, inboxFile: file)
                    await MainActor.run { [weak self] in
                        self?.finished(.saved(addition))
                    }
                }
            }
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
    private nonisolated static func addition(
        for item: InboxItem,
        isRemote: Bool,
        inboxFile: String
    )
    -> KeyboardAddition? {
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
