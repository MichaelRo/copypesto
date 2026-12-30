// SPDX-License-Identifier: MIT
import os
import PestoExtensionCore
import PestoMobileUI
import UIKit

/// The keyboard's one reader of the clipboard (ADR 0022). While the keyboard is open with Full Access it looks at the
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
    private var isVisible = false
    /// All queued capture tasks in order so `stop()` suppresses announcements without dropping already-read copies,
    /// and `cancelPending()` can cancel every queued task cleanly.
    private var queuedTasks: [Task<Void, Never>] = []
    var depositItem: @Sendable (InboxItem) async throws -> String = { item in
        guard let inbox = SharedInbox.current else { throw InboxError.noKey }
        return try await KeyboardClipboardCapture.depositToInbox(item, inbox: inbox)
    }

    var finished: (Outcome) -> Void = { _ in }

    /// Watches for new copies while open; a copy already on the clipboard when it opens is left alone.
    func start(settings: KeyboardCaptureSettings) {
        isVisible = true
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

    /// Stops polling and suppresses further UI/VoiceOver announcements while letting copies already read from the
    /// clipboard finish sealing to the inbox in order so the newest copy is never dropped on app switch.
    func stop() {
        isVisible = false
        timer?.invalidate()
        timer = nil
    }

    /// Cancels every queued task immediately (used when tearing down or when Full Access is revoked).
    func cancelPending() {
        stop()
        let tasks = queuedTasks
        queuedTasks.removeAll()
        for task in tasks {
            task.cancel()
        }
    }

    /// Waits for all queued capture tasks to finish (for deterministic tests).
    func drainPending() async {
        while let last = queuedTasks.last {
            await last.value
            if queuedTasks.last == last { break }
        }
    }

    private func poll() {
        let board = AppPasteboard.general
        let count = board.changeCount
        guard count != handledChange else { return }
        let types = board.types(forItemSet: nil)?.flatMap(\.self) ?? board.types
        let action = KeyboardCapture.decide(
            settings: settings, types: types, changeCount: count, handledChangeCount: handledChange
        )
        handledChange = count
        let isRemote = KeyboardCapture.isFromAnotherDevice(types: types)
        guard action == .save else { return }
        let providers = board.itemProviders
        // Denied at iOS's prompt, the read gives nothing, and the copy is left alone.
        guard board.changeCount == count, !providers.isEmpty,
              !providers.flatMap(\.registeredTypeIdentifiers)
                  .contains(where: ExclusionRules.concealedTypeMarkers.contains) else { return }
        enqueue { await self.save(providers, isRemote: isRemote) }
    }

    /// The text the person selected in the app and chose to save (ADR 0022). It never goes through the clipboard, so
    /// it arrives in Pesto as a share does.
    func save(selection text: String) {
        guard let item = InboxItem.text(text) else {
            notify(.notSaved)
            return
        }
        enqueue { await self.deposit(item, isRemote: false) }
    }

    private func enqueue(_ operation: @escaping @MainActor () async -> Void) {
        let previous = queuedTasks.last
        let task = Task { [weak self] in
            await previous?.value
            guard self != nil, !Task.isCancelled else { return }
            await operation()
        }
        queuedTasks.append(task)
        Task { [weak self] in
            await task.value
            self?.queuedTasks.removeAll { $0 == task }
        }
    }

    private func notify(_ outcome: Outcome) {
        guard isVisible, !Task.isCancelled else { return }
        finished(outcome)
    }

    private func save(_ providers: [NSItemProvider], isRemote: Bool) async {
        do {
            guard let item = try await QuickInboxReader.item(from: providers, budget: .keyboard) else {
                notify(.notSaved)
                return
            }
            guard !Task.isCancelled else { return }
            await deposit(item.from(.clipboard(isRemote: isRemote)), isRemote: isRemote)
        } catch {
            Self.logger.error("Reading a copy failed: \(String(describing: error), privacy: .public)")
            notify(.notSaved)
        }
    }

    private func deposit(_ item: InboxItem, isRemote: Bool) async {
        guard !Task.isCancelled else { return }
        do {
            let file = try await depositItem(item)
            guard !Task.isCancelled else { return }
            let addition = Self.addition(for: item, isRemote: isRemote, inboxFile: file)
            notify(.saved(addition))
        } catch is CancellationError {
            return
        } catch InboxError.noKey {
            notify(.needsPesto)
        } catch InboxError.full {
            notify(.full)
        } catch {
            Self.logger.error("Saving to the inbox failed: \(String(describing: error), privacy: .public)")
            notify(.notSaved)
        }
    }

    @concurrent
    private static func depositToInbox(_ item: InboxItem, inbox: SharedInbox) async throws -> String {
        try Task.checkCancellation()
        let file = try inbox.deposit(item).lastPathComponent
        try Task.checkCancellation()
        return file
    }

    /// The card the keyboard shows until Pesto has the clip: non-secret text only. Copied pictures seal to the HPKE
    /// inbox and appear in Quick Insert once Pesto opens and runs OCR secret and content-filter screening (ADR 0022).
    private nonisolated static func addition(
        for item: InboxItem,
        isRemote: Bool,
        inboxFile: String
    )
    -> KeyboardAddition? {
        guard let text = item.text else { return nil }
        return KeyboardAddition.text(text, isRemote: isRemote, date: item.createdAt, inboxFile: inboxFile)
    }
}
