// SPDX-License-Identifier: MIT
import Foundation
import os
import PestoCore

/// Editing a clip's text from the detail (ADR 0016): Core seals and judges it again, and Undo is offered as after a
/// delete. A hidden clip is edited only while it is shown.
extension MobileAppState {
    private static let editLogger = Logger(subsystem: AppIdentity.logSubsystem, category: "MobileTextEdit")

    /// Lightweight card-render/accessibility check that avoids faulting `item.blob` during scrolling.
    func canEditTextLightweight(_ item: ClipboardItem) -> Bool {
        TextEditPolicy.isOffered(
            type: item.type,
            analysisPending: item.analysisPending,
            hasBlob: item.byteSize > 0,
            byteSize: item.byteSize,
            concealment: secretReveal.concealment(for: item)
        )
    }

    func canEditText(_ item: ClipboardItem) -> Bool {
        TextEditPolicy.isOffered(
            type: item.type,
            analysisPending: item.analysisPending,
            hasBlob: item.blob != nil,
            byteSize: item.byteSize,
            concealment: secretReveal.concealment(for: item)
        )
    }

    func connectTextEdits(to library: LibraryModel) {
        library.saveTextEdit = { [weak self] edit in self?.saveFinishedTextEdit(edit) }
    }

    /// A draft is written only over the text it was started from: a clip changed by sync meanwhile keeps that change.
    /// A snippet's draft turns `{name}` into a question first, and one that loses its last placeholder is saved as a
    /// plain pinned clip, said in the Undo banner (ADR 0016).
    private func saveFinishedTextEdit(_ edit: LibraryModel.TextEditSession) {
        guard !isHistoryLockedNow(), let item = historyStore?.item(for: edit.clipID) else { return }
        let isSnippet = item.isPinned && edit.original.contains("{{")
        let text = isSnippet ? SnippetEditPolicy.prepared(edit.draft) : edit.draft
        let note = isSnippet && SnippetEditPolicy.change(from: edit.original, to: text) == .noLongerSnippet
            ? String(localized: "No longer a snippet") : nil
        let previous = pendingTextEditSave
        pendingTextEditSave = Task { [weak self] in
            await previous?.value
            if LaunchMode.current != .hostedTests {
                // Let sheet dismiss animation commit before re-encrypting and refreshing sidecars (I4).
                await Task.yield()
            }
            await self?.editText(of: item, to: text, ifStillAt: edit.revision, note: note)
        }
    }

    /// Hide in Details: what was typed into the shown secret is saved first, since a hidden clip takes no edit.
    func hideSecret(_ id: UUID, savingDraftIn library: LibraryModel) async {
        if library.isEditingText(of: id) {
            library.finishTextEdit()
            await pendingTextEditSave?.value
        }
        secretReveal.hide(id)
    }

    /// Saves `text` as the clip's, only over `revision` when one is given, and offers Undo.
    @discardableResult
    func editText(of item: ClipboardItem, to text: String, ifStillAt revision: String? = nil, note: String? = nil)
        async -> Bool
    {
        guard let service = storageService, canEditText(item) else { return false }
        let mark = service.undoHistory.recordedCount
        let before = TextArrival.drawnKey(of: item)
        do {
            let result: TextEditSaveResult = if let revision {
                try await TextEditPolicy.result(for: service.updateText(id: item.id, text: text, ifStillAt: revision))
            } else {
                try await TextEditPolicy.result(for: service.updateText(id: item.id, text: text))
            }
            switch result {
            case .saved:
                secretReveal.hide(item.id)
                await drawAgain(item, after: before)
                offerUndo(since: mark, note: note)
                return true
            case .unchanged:
                return true
            case let .refused(words):
                tell(words, isProblem: true)
            }
        } catch {
            if let refusal = TextEditPolicy.policyRefusal(for: error) {
                tell(refusal, isProblem: true)
            } else {
                Self.editLogger.error("Editing a clip failed: \(error.localizedDescription, privacy: .public)")
                tell(TextEditPolicy.failedMessage, isProblem: true)
            }
        }
        return false
    }

    /// The actor's save reaches this context's copy of the clip a moment later, and neither that merge nor a new read
    /// of the history redrew the card (seen in the simulator). So once the copy holds the new content, or the clip is
    /// gone, the history is read again, for the search text, and `textEdits` makes the grid give the card a new
    /// identity. If the merge arrives after the initial wait (e.g. cold launch contention), a bounded follow-up watcher
    /// keeps watching until it lands.
    func drawAgain(_ item: ClipboardItem, after oldHash: String) async {
        await drawAgain([(item, oldHash)])
    }

    func drawAgain(_ entries: [(ClipboardItem, String)]) async {
        guard !entries.isEmpty, !Task.isCancelled, !isHistoryLockedNow() else { return }
        pendingArrivalTask?.cancel()
        pendingArrivalTask = nil
        let epoch = pendingArrivalEpoch
        let expected = Dictionary(entries.map { ($0.0.id, $0.1) }, uniquingKeysWith: { first, _ in first })
        let itemsByID = Dictionary(entries.map { ($0.0.id, $0.0) }, uniquingKeysWith: { first, _ in first })
        for (id, oldKey) in expected {
            pendingTextArrivals[id] = oldKey
        }

        let deadline = ContinuousClock.now + drawAgainWaitTimeout
        let refreshStride = max(1, drawAgainRefreshStride)
        var tick = 1
        while !Task.isCancelled,
              !isHistoryLockedNow(),
              pendingArrivalEpoch == epoch,
              ContinuousClock.now < deadline,
              !TextArrival.hasArrived(expected, current: { id in
                  currentDrawnKey(for: id, fallback: itemsByID[id])
              })
        {
            if tick.isMultiple(of: refreshStride) {
                historyStore?.refresh()
            }
            tick += 1
            try? await Task.sleep(for: drawAgainPollInterval)
        }

        guard !Task.isCancelled, !isHistoryLockedNow(), pendingArrivalEpoch == epoch else { return }

        for (id, oldKey) in expected where hasDrawnKeyArrived(id: id, oldKey: oldKey, fallback: itemsByID[id]) {
            if pendingTextArrivals[id] == oldKey {
                pendingTextArrivals.removeValue(forKey: id)
            }
        }
        historyStore?.refresh()
        textEdits += 1
        await Task.yield()

        guard !Task.isCancelled, !isHistoryLockedNow(), pendingArrivalEpoch == epoch else { return }

        if !pendingTextArrivals.isEmpty {
            ensurePendingArrivalWatcher()
        }
    }

    func cancelPendingTextArrivals() {
        pendingArrivalEpoch &+= 1
        pendingArrivalTask?.cancel()
        pendingArrivalTask = nil
        pendingTextArrivals.removeAll()
    }

    private func currentDrawnKey(for id: UUID, fallback: ClipboardItem? = nil) -> String? {
        #if DEBUG
        if let reader = drawnKeyReader {
            return reader(id, fallback)
        }
        #endif
        guard let current = historyStore?.item(for: id) ?? fallback else { return nil }
        return current.modelContext == nil || current.isDeleted ? nil : TextArrival.drawnKey(of: current)
    }

    private func hasDrawnKeyArrived(id: UUID, oldKey: String, fallback: ClipboardItem? = nil) -> Bool {
        currentDrawnKey(for: id, fallback: fallback).map { $0 != oldKey } ?? true
    }

    private func ensurePendingArrivalWatcher() {
        pendingArrivalTask?.cancel()
        let epoch = pendingArrivalEpoch
        pendingArrivalTask = Task { [weak self] in
            guard let self else { return }
            let deadline = ContinuousClock.now + self.drawAgainFollowUpTimeout
            var interval = self.drawAgainFollowUpInterval
            let maxInterval = max(interval, .seconds(1))

            while !Task.isCancelled,
                  self.pendingArrivalEpoch == epoch,
                  ContinuousClock.now < deadline,
                  !self.pendingTextArrivals.isEmpty
            {
                try? await Task.sleep(for: interval)
                guard !Task.isCancelled, self.pendingArrivalEpoch == epoch else { return }
                guard !self.isHistoryLockedNow(), let store = self.historyStore else {
                    self.cancelPendingTextArrivals()
                    return
                }
                store.refresh()
                let snapshot = self.pendingTextArrivals
                var anyArrived = false
                for (id, oldKey) in snapshot where self.hasDrawnKeyArrived(id: id, oldKey: oldKey) {
                    if self.pendingTextArrivals[id] == oldKey {
                        self.pendingTextArrivals.removeValue(forKey: id)
                        anyArrived = true
                    }
                }
                if anyArrived {
                    self.textEdits += 1
                }
                interval = min(interval * 2, maxInterval)
            }

            guard !Task.isCancelled, self.pendingArrivalEpoch == epoch else { return }
            self.pendingTextArrivals.removeAll()
            self.pendingArrivalTask = nil
        }
    }
}
