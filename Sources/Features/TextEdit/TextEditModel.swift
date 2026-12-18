// SPDX-License-Identifier: MIT
import Foundation
import Observation
import PestoCore

enum SnippetNote: Equatable {
    case noLongerSnippet
}

/// What a save of the Clip window's text came to, with the clip's content hash after it (the revision the next save
/// starts from; nil when unknown).
typealias TextEditCommit = TextEditPolicy.Commit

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
    var draft: String {
        didSet { if draft != oldValue { snippetNote = nil } }
    }

    private(set) var message: String?
    /// A pinned clip is a snippet while its text holds a placeholder; its `{name}` becomes a question on save.
    private(set) var isPinned: Bool
    /// Said quietly after a save that took a snippet's last placeholder away (ADR 0120); the next edit clears it.
    private(set) var snippetNote: SnippetNote?
    /// Make Question is waiting for the on-device model's name.
    private(set) var isNamingQuestion = false
    private(set) var isSaving = false
    @ObservationIgnored private let save: (UUID, String, String) async -> TextEditCommit
    /// Make Question on a clip that is not pinned: clip, title, text, revision (ADR 0120).
    @ObservationIgnored private let makeSnippet: (UUID, String, String, String) async -> TextEditCommit
    /// The on-device model's name for a question made from a selection, nil when it is unavailable or slow.
    @ObservationIgnored private let nameQuestion: (String, NSRange) async -> String?
    @ObservationIgnored private var textHasFocus = false
    @ObservationIgnored private var questionsHaveFocus = false
    @ObservationIgnored var onClose: (() -> Void)?
    /// True when a save would raise Touch ID first; a save the person did not ask for then waits (ADR 0118).
    @ObservationIgnored var asksToUnlock: () -> Bool = { false }
    @ObservationIgnored private var pendingSave: Task<Bool, Never>?
    /// The save the close button started, which closes the window when it succeeds.
    @ObservationIgnored private(set) var closing: Task<Void, Never>?

    init(
        clipID: UUID, text: String, revision: String, isMonospaced: Bool, isEditable: Bool = true,
        focusesText: Bool = false, isPinned: Bool = false,
        makeSnippet: @escaping (UUID, String, String, String) async -> TextEditCommit = { _, _, _, _ in
            TextEditCommit(result: .refused(TextEditPolicy.failedMessage), revision: nil)
        },
        nameQuestion: @escaping (String, NSRange) async -> String? = { _, _ in nil },
        save: @escaping (UUID, String, String) async -> TextEditCommit
    ) {
        self.clipID = clipID
        original = text
        self.revision = revision
        self.isMonospaced = isMonospaced
        self.isEditable = isEditable
        self.focusesText = focusesText
        draft = text
        self.isPinned = isPinned
        self.makeSnippet = makeSnippet
        self.nameQuestion = nameQuestion
        self.save = save
    }

    var hasUnsavedChanges: Bool {
        draft != original
    }

    /// The card edits a snippet: the tokens are highlighted and Insert is offered.
    var isSnippet: Bool {
        isPinned && original.contains("{{")
    }

    /// Gives the window another clip; only while nothing is typed, so a draft is never thrown away.
    func load(
        clipID: UUID, text: String, revision: String, isMonospaced: Bool, isEditable: Bool = true,
        focusesText: Bool = false, isPinned: Bool = false
    ) {
        guard !hasUnsavedChanges else { return }
        self.clipID = clipID
        self.isPinned = isPinned
        snippetNote = nil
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

    private func send(_ typed: String) async -> Bool {
        // Only a snippet's braces become questions: a pinned clip of code keeps `{name}` as it was typed.
        let sent = isSnippet ? SnippetEditPolicy.prepared(typed) : typed
        isSaving = true
        message = nil
        let commit = await save(clipID, sent, revision)
        isSaving = false
        if let refusal = commit.result.refusal {
            message = refusal
            return false
        }
        let before = original
        original = sent
        if let next = commit.revision { revision = next }
        guard draft == typed else { return false }
        draft = sent
        if isPinned, SnippetEditPolicy.change(from: before, to: sent) == .noLongerSnippet {
            snippetNote = .noLongerSnippet
        }
        return true
    }

    static let focusSettling = Duration.milliseconds(150)

    /// The text view and the questions section report focus here. They count as one place (ADR 0120): moving between
    /// them saves nothing, and leaving both saves quietly once focus has settled.
    @discardableResult
    func focusMoved(text: Bool? = nil, questions: Bool? = nil) -> Task<Void, Never>? {
        if let text { textHasFocus = text }
        if let questions { questionsHaveFocus = questions }
        guard !textHasFocus, !questionsHaveFocus else { return nil }
        return Task {
            // A field losing focus reports before the next one gains it, sometimes a run-loop turn apart.
            try? await Task.sleep(for: Self.focusSettling)
            guard !textHasFocus, !questionsHaveFocus else { return }
            await saveIfChanged(quietly: true)
        }
    }

    /// Make Question (ADR 0120): the selection, or a question at the caret, becomes `{{input:…}}`. In a pinned clip it
    /// is an edit like any other; a clip that is not pinned becomes a snippet in one write that also carries what was
    /// typed before, so one Undo takes it all back. Returns where the question's name now is, to select it.
    func makeQuestion(selection: NSRange, title: String, fallbackName: String) async -> NSRange? {
        guard isEditable, !isSaving, !isNamingQuestion else { return nil }
        while let running = pendingSave {
            _ = await running.value
            if pendingSave == running { pendingSave = nil }
        }
        let possible = SnippetEditPolicy.makingQuestion(in: draft, selection: selection, fallbackName: fallbackName)
        guard possible != nil else { return nil }
        let asked = draft
        let askedClip = clipID
        isNamingQuestion = true
        let name = await nameQuestion(asked, selection)
        isNamingQuestion = false
        guard clipID == askedClip, draft == asked, let made = SnippetEditPolicy.makingQuestion(
            in: draft, selection: selection, name: name, fallbackName: fallbackName
        ) else { return nil }
        if isPinned {
            draft = made.text
            return made.nameRange
        }
        // A save asked for while this runs (focus leaving, a close) waits for it, so nothing is sent over the old
        // revision.
        let running = Task { await convert(made.text, title: title, from: asked) }
        pendingSave = running
        let converted = await running.value
        if pendingSave == running { pendingSave = nil }
        return converted ? made.nameRange : nil
    }

    private func convert(_ text: String, title: String, from asked: String) async -> Bool {
        isSaving = true
        message = nil
        let commit = await makeSnippet(clipID, title, text, revision)
        isSaving = false
        if let refusal = commit.result.refusal {
            message = refusal
            return false
        }
        isPinned = true
        original = text
        if draft == asked { draft = text }
        if let next = commit.revision { revision = next }
        return true
    }

    /// The clip was pinned or unpinned elsewhere in the window (its chip) or by sync.
    func setPinned(_ pinned: Bool) {
        isPinned = pinned
    }

    /// Esc, ⌘W, ⌘Return and the close button: the edit is kept, then the window closes. A refusal keeps it open with
    /// the reason.
    func closeKeepingEdits() async {
        if await saveIfChanged() { onClose?() }
    }

    /// The window's Esc: after a refused save it closes without the draft, otherwise it closes with the edit kept. The
    /// steps that need no save happen at once, so the key closes the window in the same turn; the save, when there is
    /// one, is the returned task.
    @discardableResult
    func escape() -> Task<Void, Never>? {
        if message != nil || !hasUnsavedChanges {
            onClose?()
        } else {
            return Task { await closeKeepingEdits() }
        }
        return nil
    }

    /// The close button and ⌘W: never a dead end. A refused save (the clip changed or went meanwhile) lets the window
    /// go as a second Esc would, and an unsaved edit is saved first. True when the window may close now.
    func windowShouldClose() -> Bool {
        guard hasUnsavedChanges, message == nil else { return true }
        closing = Task { await closeKeepingEdits() }
        return false
    }

    /// Words for the window from a change made elsewhere in it (Not a Secret refused).
    func say(_ words: String) {
        message = words
    }

    /// The clip became a secret or was covered while open (ADR 0003): save silently if unlocked so screen-sharing cover
    /// never triggers a passive Touch ID prompt, then clear the text from the window.
    func conceal() async {
        guard isEditable else { return }
        await saveIfChanged(quietly: true)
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
