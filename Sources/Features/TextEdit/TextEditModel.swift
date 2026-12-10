// SPDX-License-Identifier: MIT
import Foundation
import Observation
import PestoCore

/// What a save of the Clip window's text came to, with the clip's content hash after it (the revision the next save
/// starts from; nil when unknown).
struct TextEditCommit: Equatable {
    let result: TextEditSaveResult
    let revision: String?
}

/// What the Clip window (ADRs 0071, 0118) holds for one clip: the text as last saved, the revision it was read at, the
/// draft and the last refusal. There is no Save: leaving the text, ⌘S and closing the window save a real change, and a
/// draft is written only over the revision it started from. `isEditable` is false for a clip whose content is not text
/// the person may edit (a picture, a file, a hidden secret); the window then shows the content and edits the details.
@MainActor
@Observable
final class TextEditModel {
    private(set) var clipID: UUID
    private(set) var original: String
    private(set) var revision: String
    private(set) var isMonospaced: Bool
    private(set) var isEditable: Bool
    /// Edit Text asks for the text's focus; Show Details (⌘I) opens with nothing focused (ADR 0118).
    private(set) var focusesText: Bool
    var draft: String
    private(set) var message: String?
    private(set) var isSaving = false
    /// The snippet being made from this clip (ADR 0075); nil while the window edits the plain text.
    private(set) var snippetDraft: SnippetEditorDraft?
    @ObservationIgnored private let save: (UUID, String, String) async -> TextEditCommit
    @ObservationIgnored private let saveSnippet: (UUID, String, String) async -> TextEditSaveResult
    @ObservationIgnored var onClose: (() -> Void)?
    /// True when a save would raise Touch ID first; a save the person did not ask for then waits (ADR 0118).
    @ObservationIgnored var asksToUnlock: () -> Bool = { false }
    @ObservationIgnored private var pendingSave: Task<Bool, Never>?
    /// The save the close button started, which closes the window when it succeeds.
    @ObservationIgnored private(set) var closing: Task<Void, Never>?

    init(
        clipID: UUID, text: String, revision: String, isMonospaced: Bool, isEditable: Bool = true,
        focusesText: Bool = false,
        saveSnippet: @escaping (UUID, String, String) async -> TextEditSaveResult = { _, _, _ in
            .refused(TextEditPolicy.failedMessage)
        },
        save: @escaping (UUID, String, String) async -> TextEditCommit
    ) {
        self.clipID = clipID
        original = text
        self.revision = revision
        self.isMonospaced = isMonospaced
        self.isEditable = isEditable
        self.focusesText = focusesText
        draft = text
        self.saveSnippet = saveSnippet
        self.save = save
    }

    var hasUnsavedChanges: Bool {
        draft != original || snippetDraft != nil
    }

    /// Gives the window another clip; only while nothing is typed, so a draft is never thrown away.
    func load(
        clipID: UUID, text: String, revision: String, isMonospaced: Bool, isEditable: Bool = true,
        focusesText: Bool = false
    ) {
        guard !hasUnsavedChanges else { return }
        snippetDraft = nil
        self.clipID = clipID
        original = text
        self.revision = revision
        self.isMonospaced = isMonospaced
        self.isEditable = isEditable
        self.focusesText = focusesText
        draft = text
        message = nil
    }

    /// Focus leaving the text, the window losing key, ⌘S, or a close: a real change is saved and the window stays; a
    /// blank text gets the stored one back. True when nothing is left unsaved. A save still running (focus left a
    /// moment before ⌘W) is waited for first, so a close never returns early and a draft is never sent twice. A
    /// `quietly` save (one the person did not ask for) keeps the draft instead of raising Touch ID.
    @discardableResult
    func saveIfChanged(quietly: Bool = false) async -> Bool {
        while let running = pendingSave {
            _ = await running.value
            if pendingSave == running { pendingSave = nil }
        }
        guard isEditable else { return !hasUnsavedChanges }
        switch TextEditPolicy.onLeave(original: original, draft: draft) {
        case .nothing:
            return true
        case .restore:
            draft = original
            return true
        case .save:
            if quietly, asksToUnlock() { return false }
        }
        let sent = draft
        let running = Task { await send(sent) }
        pendingSave = running
        let saved = await running.value
        if pendingSave == running { pendingSave = nil }
        return saved
    }

    private func send(_ sent: String) async -> Bool {
        isSaving = true
        message = nil
        let commit = await save(clipID, sent, revision)
        isSaving = false
        if let refusal = commit.result.refusal {
            message = refusal
            return false
        }
        original = sent
        if let next = commit.revision { revision = next }
        return draft == sent
    }

    /// Esc, ⌘W, ⌘Return and the close button: the edit is kept, then the window closes. A refusal keeps it open with
    /// the reason.
    func closeKeepingEdits() async {
        guard snippetDraft == nil else { return }
        if await saveIfChanged() { onClose?() }
    }

    /// The window's Esc steps back one level: out of the snippet editor, then (after a refused save) closing without
    /// it, then closing with the edit kept. The steps that need no save happen at once, so the key closes the window in
    /// the same turn; the save, when there is one, is the returned task.
    @discardableResult
    func escape() -> Task<Void, Never>? {
        if snippetDraft != nil {
            endSnippet()
        } else if message != nil || !hasUnsavedChanges {
            onClose?()
        } else {
            return Task { await closeKeepingEdits() }
        }
        return nil
    }

    /// The close button and ⌘W: never a dead end. A snippet draft is left for the text it started from, a refused save
    /// (the clip changed or went meanwhile) lets the window go as a second Esc would, and an unsaved edit is saved
    /// first. True when the window may close now.
    func windowShouldClose() -> Bool {
        if snippetDraft != nil { endSnippet() }
        guard hasUnsavedChanges, message == nil else { return true }
        closing = Task { await closeKeepingEdits() }
        return false
    }

    /// Turns the window to the snippet editor, seeded with the text as it is typed now, so an unsaved edit is kept.
    func beginSnippet(title: String) {
        guard isEditable, !isSaving else { return }
        snippetDraft = SnippetEditorDraft(clipID: clipID, title: title, text: draft)
        message = nil
    }

    /// Back to the plain text, as it was typed before the snippet editor opened.
    func endSnippet() {
        snippetDraft = nil
        message = nil
    }

    func commitSnippet(_ snippet: SnippetEditorDraft) async {
        guard snippetDraft != nil, !isSaving else { return }
        snippetDraft = snippet
        isSaving = true
        message = nil
        let result = await saveSnippet(clipID, snippet.title, snippet.text)
        isSaving = false
        if let refusal = result.refusal {
            message = refusal
            return
        }
        snippetDraft = nil
        onClose?()
    }

    /// Words for the window from a change made elsewhere in it (Not a Secret refused).
    func say(_ words: String) {
        message = words
    }

    /// The clip became a secret while open (ADR 0003): what was typed is saved first, then the text leaves the window.
    func conceal() async {
        guard isEditable else { return }
        snippetDraft = nil
        await saveIfChanged()
        isEditable = false
        original = ""
        draft = ""
        message = nil
    }

    /// Closes the window and drops the draft: the cover's Close and the History Lock.
    func close() {
        onClose?()
    }
}
