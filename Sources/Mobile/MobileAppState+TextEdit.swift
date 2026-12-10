// SPDX-License-Identifier: MIT
import Foundation
import os
import PestoCore

/// Editing a clip's text from the detail (ADR 0048): Core seals and judges it again, and Undo is offered as after a
/// delete. A hidden clip is edited only while it is shown.
extension MobileAppState {
    private static let editLogger = Logger(subsystem: AppIdentity.logSubsystem, category: "MobileTextEdit")

    func canEditText(_ item: ClipboardItem) -> Bool {
        item.blob != nil
            && TextEditOutcome.isEditable(type: item.type, analysisPending: item.analysisPending)
            && !secretReveal.concealment(for: item).isConcealed
    }

    func connectTextEdits(to library: LibraryModel) {
        library.saveTextEdit = { [weak self] edit in self?.saveFinishedTextEdit(edit) }
    }

    /// A draft is written only over the text it was started from: a clip changed by sync meanwhile keeps that change.
    /// A snippet's draft turns `{name}` into a question first, and one that loses its last placeholder is saved as a
    /// plain pinned clip, said in the Undo banner (ADR 0120).
    private func saveFinishedTextEdit(_ edit: LibraryModel.TextEditSession) {
        guard !isHistoryLockedNow(), let item = historyStore?.item(for: edit.clipID) else { return }
        let isSnippet = item.isPinned && edit.original.contains("{{")
        let text = isSnippet ? SnippetEditPolicy.prepared(edit.draft) : edit.draft
        let note = isSnippet && SnippetEditPolicy.change(from: edit.original, to: text) == .noLongerSnippet
            ? String(localized: "No longer a snippet") : nil
        let previous = pendingTextEditSave
        pendingTextEditSave = Task { [weak self] in
            await previous?.value
            await self?.editText(of: item, to: text, ifStillAt: edit.revision, note: note)
        }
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
            let result: TextEditSaveResult
            if let revision {
                let write = try await service.updateText(id: item.id, text: text, ifStillAt: revision)
                result = write == .stale ? .refused(Self.changedElsewhere) : TextEditPolicy.result(for: write)
            } else {
                result = try await TextEditPolicy.result(for: service.updateText(id: item.id, text: text))
            }
            switch result {
            case .saved:
                await drawAgain(item, after: before)
                offerUndo(since: mark, note: note)
                return true
            case .unchanged:
                return true
            case let .refused(words):
                tell(words, isProblem: true)
            }
        } catch let refusal as ClipSizePolicy.TooLarge {
            tell(refusal.message, isProblem: true)
        } catch {
            Self.editLogger.error("Editing a clip failed: \(error.localizedDescription, privacy: .public)")
            tell(String(localized: "Couldn\u{2019}t save the change."), isProblem: true)
        }
        return false
    }

    static var changedElsewhere: String {
        String(localized: "The clip changed on another device, so your edit wasn\u{2019}t saved.")
    }

    /// The actor's save reaches this context's copy of the clip a moment later, and neither that merge nor a new read
    /// of the history redrew the card (seen in the simulator). So once the copy holds the new content, or the clip is
    /// gone (two seconds at most), the history is read again, for the search text, and `textEdits` makes the grid give
    /// the card a new identity.
    func drawAgain(_ item: ClipboardItem, after oldHash: String) async {
        await drawAgain([(item, oldHash)])
    }

    func drawAgain(_ entries: [(ClipboardItem, String)]) async {
        guard !entries.isEmpty else { return }
        let expected = Dictionary(entries.map { ($0.0.id, $0.1) }, uniquingKeysWith: { first, _ in first })
        let itemsByID = Dictionary(entries.map { ($0.0.id, $0.0) }, uniquingKeysWith: { first, _ in first })
        let deadline = ContinuousClock.now + .seconds(5)
        while ContinuousClock.now < deadline, !TextArrival.hasArrived(expected, current: { id in
            guard let fallback = itemsByID[id] else { return nil }
            let current = historyStore?.item(for: id) ?? fallback
            return current.modelContext == nil || current.isDeleted ? nil : TextArrival.drawnKey(of: current)
        }) {
            historyStore?.refresh()
            try? await Task.sleep(for: .milliseconds(20))
        }
        historyStore?.refresh()
        textEdits += 1
        await Task.yield()
    }
}
