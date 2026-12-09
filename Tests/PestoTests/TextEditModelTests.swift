// SPDX-License-Identifier: MIT
import AppKit
import Foundation
import PestoCore
import SwiftData
import SwiftUI
import Testing
@testable import Pesto

@Suite("The Clip window's text draft (ADR 0118)")
@MainActor
struct TextEditModelTests {
    private final class Store {
        var sent: [String] = []
        var answer = TextEditSaveResult.saved
        var nextRevision = "r2"
    }

    private func model(_ text: String = "old", store: Store, closed: @escaping () -> Void = {}) -> TextEditModel {
        let model = TextEditModel(clipID: UUID(), text: text, revision: "r1", isMonospaced: false) { _, draft, _ in
            store.sent.append(draft)
            return TextEditCommit(result: store.answer, revision: store.nextRevision)
        }
        model.onClose = closed
        return model
    }

    @Test("leaving a changed text saves it, keeps the window, and the next save starts from what was saved")
    func whenLeavingAChangedText_thenItSavesInPlace() async {
        let store = Store()
        var closed = false
        let model = model(store: store) { closed = true }
        model.draft = "new"

        await model.saveIfChanged()

        #expect(store.sent == ["new"])
        #expect(!closed)
        #expect(model.original == "new")
        #expect(model.revision == "r2")
        #expect(!model.hasUnsavedChanges)
    }

    @Test("an unchanged text is never sent, and a blank one puts the stored text back without a word")
    func whenUnchangedOrBlank_thenNothingIsSent() async {
        let store = Store()
        let model = model(store: store)
        await model.saveIfChanged()
        model.draft = "  \n "
        await model.saveIfChanged()

        #expect(store.sent.isEmpty)
        #expect(model.draft == "old")
        #expect(model.message == nil)
    }

    private final class Gate {
        var sent: [String] = []
        var release: CheckedContinuation<Void, Never>?
    }

    @Test("a close that arrives while the focus-loss save runs waits for it, then closes without sending twice")
    func whenClosedDuringTheFocusLossSave_thenItWaitsAndCloses() async {
        let gate = Gate()
        let model = TextEditModel(clipID: UUID(), text: "old", revision: "r1", isMonospaced: false) { _, draft, _ in
            gate.sent.append(draft)
            await withCheckedContinuation { gate.release = $0 }
            return TextEditCommit(result: .saved, revision: "r2")
        }
        var closed = false
        model.onClose = { closed = true }
        model.draft = "new"

        let leaving = Task { await model.saveIfChanged() }
        while gate.release == nil {
            await Task.yield()
        }
        let closing = Task { await model.closeKeepingEdits() }
        for _ in 0..<5 {
            await Task.yield()
        }
        gate.release?.resume()
        _ = await leaving.value
        await closing.value

        #expect(closed)
        #expect(gate.sent == ["new"])
        #expect(!model.hasUnsavedChanges)
    }

    @Test("closing keeps the edit: it saves, then closes")
    func whenClosedWithAnEdit_thenItSavesAndCloses() async {
        let store = Store()
        var closed = false
        let model = model(store: store) { closed = true }
        model.draft = "kept"

        await model.closeKeepingEdits()

        #expect(store.sent == ["kept"])
        #expect(closed)
    }

    @Test("a refused save keeps the window with the reason, and Esc again closes it and drops the draft")
    func whenSaveRefusedOnClose_thenSecondEscapeDropsTheDraft() async {
        let store = Store()
        store.answer = .refused("Too large")
        var closed = false
        let model = model(store: store) { closed = true }
        model.draft = "huge"

        await model.closeKeepingEdits()
        #expect(!closed)
        #expect(model.message == "Too large")

        await model.escape()?.value
        #expect(closed)
        #expect(store.sent == ["huge"], "the second Esc sends nothing")
    }

    @Test("a clip changed elsewhere since the draft started keeps its change, and the window says so")
    func whenTheClipChangedMeanwhile_thenTheWindowStaysWithTheWords() async {
        let store = Store()
        store.answer = TextEditPolicy.staleResult
        var closed = false
        let model = model(store: store) { closed = true }
        model.draft = "mine"

        await model.closeKeepingEdits()

        #expect(!closed)
        #expect(model.message == TextEditPolicy.staleResult.refusal)
    }

    @Test("after a refused save the close button lets the window go, as a second Esc does, and sends nothing more")
    func whenClosedByButtonAfterARefusal_thenTheWindowMayClose() async {
        let store = Store()
        store.answer = TextEditPolicy.staleResult
        let model = model(store: store)
        model.draft = "mine"
        await model.closeKeepingEdits()

        #expect(model.windowShouldClose())
        #expect(store.sent == ["mine"])
    }

    @Test("the close button with a changed text saves it before the window goes")
    func whenClosedByButtonWithAChange_thenSavedFirst() async {
        let store = Store()
        var closed = false
        let model = model(store: store) { closed = true }
        model.draft = "typed"

        #expect(!model.windowShouldClose())
        await model.saveIfChanged()

        #expect(store.sent == ["typed"])
        #expect(closed)
    }

    @Test("the close button in the snippet editor keeps the text typed before Make Snippet")
    func whenClosedByButtonInTheSnippetEditor_thenTheTextIsSaved() async {
        let store = Store()
        let model = model(store: store)
        model.draft = "typed first"
        model.beginSnippet(title: "Reply")

        #expect(!model.windowShouldClose())
        await model.saveIfChanged()

        #expect(model.snippetDraft == nil)
        #expect(store.sent == ["typed first"])
    }

    @Test("a save the person did not ask for waits while the lock would ask for Touch ID, and keeps the draft")
    func whenAQuietSaveWouldAskToUnlock_thenNothingIsSentAndTheDraftStays() async {
        let store = Store()
        let model = model(store: store)
        model.asksToUnlock = { true }
        model.draft = "typed"

        #expect(await model.saveIfChanged(quietly: true) == false)
        #expect(store.sent.isEmpty)
        #expect(model.draft == "typed")

        await model.saveIfChanged()
        #expect(store.sent == ["typed"], "an asked-for save still goes ahead")
    }

    @Test("a clip made a secret while open saves what was typed, then its text leaves the window")
    func whenTheClipBecomesASecret_thenTheTextIsSavedAndCleared() async {
        let store = Store()
        let model = model(store: store)
        model.draft = "typed before"

        await model.conceal()

        #expect(store.sent == ["typed before"])
        #expect(!model.isEditable)
        #expect(model.draft.isEmpty)
        #expect(!model.hasUnsavedChanges)
    }

    @Test("Esc with nothing typed closes at once")
    func whenEscapeWithNothingTyped_thenClosed() async {
        let store = Store()
        var closed = false
        let model = model(store: store) { closed = true }

        await model.escape()?.value

        #expect(closed)
        #expect(store.sent.isEmpty)
    }

    @Test("Make Snippet starts from the text as typed, and Esc goes back to it without closing the window")
    func whenSnippetBegunAndCancelled_thenTheTypedTextStays() async {
        var closed = false
        let model = model("Hi Anna", store: Store()) { closed = true }
        model.draft = "Hi Anna, thanks"

        model.beginSnippet(title: "Reply")

        #expect(model.snippetDraft?.text == "Hi Anna, thanks")
        #expect(model.snippetDraft?.title == "Reply")
        #expect(model.snippetDraft?.clipID == model.clipID)
        await model.escape()?.value
        #expect(model.snippetDraft == nil)
        #expect(!closed)
        #expect(model.draft == "Hi Anna, thanks")
    }

    @Test("a snippet save sends the clip, the name and the text, and a refusal keeps the editor open with its words")
    func whenSnippetSaved_thenItClosesOrSaysWhy() async throws {
        struct Sent: Equatable {
            let clip: UUID
            let title: String
            let text: String
        }
        var sent: [Sent] = []
        var answer = TextEditSaveResult.refused("Add a placeholder")
        var closed = false
        let id = UUID()
        let model = TextEditModel(
            clipID: id, text: "Hi Anna", revision: "r1", isMonospaced: false,
            saveSnippet: { clip, title, text in
                sent.append(Sent(clip: clip, title: title, text: text))
                return answer
            },
            save: { _, _, _ in TextEditCommit(result: .saved, revision: nil) }
        )
        model.onClose = { closed = true }
        model.beginSnippet(title: "")
        var snippet = try #require(model.snippetDraft)
        snippet.text = "Hi {{input:name}}"
        snippet.title = "Greeting"

        await model.commitSnippet(snippet)

        #expect(model.message == "Add a placeholder")
        #expect(!closed)
        #expect(model.snippetDraft?.text == "Hi {{input:name}}", "the typed snippet survives a refusal")

        answer = .saved
        await model.commitSnippet(snippet)

        #expect(closed)
        #expect(sent.count == 2)
        #expect(sent.last == Sent(clip: id, title: "Greeting", text: "Hi {{input:name}}"))
    }

    @Test("another clip never replaces a snippet being made")
    func whenSnippetOpen_thenLoadKeepsIt() {
        let model = model("first", store: Store())
        model.beginSnippet(title: "")

        model.load(clipID: UUID(), text: "second", revision: "x", isMonospaced: false)

        #expect(model.original == "first")
        #expect(model.snippetDraft != nil)
    }

    @Test("closing the window (the cover's Close, the lock) closes it even while a snippet is being made")
    func whenClosedInSnippetMode_thenTheWindowCloses() {
        var closed = false
        let model = model("words", store: Store()) { closed = true }
        model.beginSnippet(title: "")

        model.close()

        #expect(closed)
    }
}
