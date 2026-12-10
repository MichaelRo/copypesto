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
        await model.closing?.value

        #expect(store.sent == ["typed"])
        #expect(closed)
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

    private struct Conversion {
        let title: String
        let text: String
        let revision: String
    }

    private final class Conversions {
        var sent: [Conversion] = []
        var answer = TextEditSaveResult.saved
    }

    private func snippetModel(
        _ text: String, pinned: Bool, store: Store, conversions: Conversions = Conversions(),
        modelName: String? = nil
    )
    -> TextEditModel {
        TextEditModel(
            clipID: UUID(), text: text, revision: "r1", isMonospaced: false, isPinned: pinned,
            makeSnippet: { _, title, made, revision in
                conversions.sent.append(Conversion(title: title, text: made, revision: revision))
                return TextEditCommit(result: conversions.answer, revision: "r9")
            },
            nameQuestion: { _, _ in modelName },
            save: { _, draft, _ in
                store.sent.append(draft)
                return TextEditCommit(result: store.answer, revision: store.nextRevision)
            }
        )
    }

    @Test("focus leaving while Make Question writes sends nothing over the old revision, and keeps later typing")
    func whenLeftDuringTheConversion_thenTheSaveWaitsForIt() async {
        let gate = Gate()
        var saved: [String] = []
        let model = TextEditModel(
            clipID: UUID(), text: "Hi Dana", revision: "r1", isMonospaced: false,
            makeSnippet: { _, _, _, _ in
                await withCheckedContinuation { gate.release = $0 }
                return TextEditCommit(result: .saved, revision: "r2")
            },
            save: { _, draft, revision in
                saved.append("\(revision) \(draft)")
                return TextEditCommit(result: .saved, revision: "r3")
            }
        )
        model.draft = "Hi Dana, thanks"
        let making = Task {
            await model.makeQuestion(selection: NSRange(location: 3, length: 4), title: "", fallbackName: "question")
        }
        while gate.release == nil {
            await Task.yield()
        }
        let leaving = Task { await model.saveIfChanged() }
        for _ in 0..<5 {
            await Task.yield()
        }
        #expect(saved.isEmpty, "the save waits for the conversion")
        model.draft = "Hi Dana, thanks!"

        gate.release?.resume()
        _ = await making.value
        _ = await leaving.value

        #expect(model.draft.hasSuffix("thanks!"), "what was typed meanwhile is never overwritten")
        #expect(saved == ["r2 Hi Dana, thanks!"])
    }

    @Test("a snippet's {name} becomes a question before it is written, and the card shows what was saved")
    func whenSnippetSaves_thenBracesBecomeQuestions() async {
        let store = Store()
        let model = snippetModel("Hi {{date}}", pinned: true, store: store)
        model.draft = "Hi {name}"

        await model.saveIfChanged()

        #expect(store.sent == ["Hi {{input:name}}"])
        #expect(model.draft == "Hi {{input:name}}")
        #expect(!model.hasUnsavedChanges)
    }

    @Test("a plain clip's braces are its own text and are written as typed")
    func whenPlainClipSaves_thenBracesStay() async {
        let store = Store()
        let model = snippetModel("let x = 1", pinned: false, store: store)
        model.draft = "let x = {y}"

        await model.saveIfChanged()

        #expect(store.sent == ["let x = {y}"])
    }

    @Test("a pinned clip that is not a snippet keeps its braces: pinned code never becomes a snippet by being edited")
    func whenPinnedPlainClipSaves_thenBracesStay() async {
        let store = Store()
        let model = snippetModel(#"let s = "{name}""#, pinned: true, store: store)
        model.draft = #"let s = "{name}!""#

        await model.saveIfChanged()

        #expect(store.sent == [#"let s = "{name}!""#])
    }

    @Test("removing a snippet's last placeholder saves, says it is no longer a snippet, and the next edit clears it")
    func whenLastPlaceholderRemoved_thenSavedWithAQuietNote() async {
        let store = Store()
        var closed = false
        let model = snippetModel("Thanks, {{input:name}}!", pinned: true, store: store)
        model.onClose = { closed = true }
        model.draft = "Thanks, everyone!"

        await model.saveIfChanged()

        #expect(store.sent == ["Thanks, everyone!"])
        #expect(model.message == nil, "it is not a refusal")
        #expect(model.snippetNote == .noLongerSnippet)
        #expect(!closed)
        model.draft = "Thanks, everyone!!"
        #expect(model.snippetNote == nil)
    }

    @Test("Make Question on a plain clip makes it a snippet in one write that carries what was typed, and stays open")
    func whenMakeQuestionOnAPlainClip_thenOneConversionAndTheWindowStays() async throws {
        let store = Store()
        let conversions = Conversions()
        var closed = false
        let model = snippetModel("Hi Dana", pinned: false, store: store, conversions: conversions)
        model.onClose = { closed = true }
        model.draft = "Hi Dana, thanks"

        let name = try #require(await model.makeQuestion(
            selection: NSRange(location: 3, length: 4), title: "Reply", fallbackName: "question"
        ))

        #expect(store.sent.isEmpty, "the typed text is not saved on its own, so one Undo takes everything back")
        #expect(conversions.sent.count == 1)
        #expect(conversions.sent.first?.text == #"Hi {{input:question default="Dana"}}, thanks"#)
        #expect(conversions.sent.first?.title == "Reply")
        #expect(conversions.sent.first?.revision == "r1")
        #expect(model.isPinned)
        #expect(model.revision == "r9")
        #expect(model.original == model.draft)
        #expect((model.draft as NSString).substring(with: name) == "question")
        #expect(!closed)
    }

    @Test("the on-device model's name names the question, and the selected words stay its default")
    func whenTheModelNamesTheQuestion_thenItsNameIsUsed() async throws {
        let model = snippetModel("Hi {{date}} Dana", pinned: true, store: Store(), modelName: "first name")

        let name = try #require(await model.makeQuestion(
            selection: NSRange(location: 12, length: 4), title: "", fallbackName: "question"
        ))

        #expect(model.draft == #"Hi {{date}} {{input:first name default="Dana"}}"#)
        #expect((model.draft as NSString).substring(with: name) == "first name")
    }

    @Test("a refused Make Question keeps the text as typed and says why")
    func whenMakeQuestionRefused_thenTheTypedTextStays() async {
        let conversions = Conversions()
        conversions.answer = .refused("The clip changed while you were editing, so your edit wasn\u{2019}t saved.")
        let model = snippetModel("Hi Dana", pinned: false, store: Store(), conversions: conversions)

        let name = await model.makeQuestion(
            selection: NSRange(location: 3, length: 4), title: "", fallbackName: "question"
        )

        #expect(name == nil)
        #expect(model.draft == "Hi Dana")
        #expect(!model.isPinned)
        #expect(model.message != nil)
    }

    @Test("Make Question in a snippet only edits the text, which saves like any edit")
    func whenMakeQuestionInASnippet_thenItIsAnEdit() async {
        let store = Store()
        let conversions = Conversions()
        let model = snippetModel("Hi {{date}} Dana", pinned: true, store: store, conversions: conversions)

        _ = await model.makeQuestion(
            selection: NSRange(location: 12, length: 4), title: "", fallbackName: "question"
        )

        #expect(conversions.sent.isEmpty)
        #expect(store.sent.isEmpty)
        #expect(model.draft == #"Hi {{date}} {{input:question default="Dana"}}"#)
    }

    @Test("moving from the text to the questions saves nothing; leaving both saves once")
    func whenFocusMovesBetweenTextAndQuestions_thenOneSaveOnLeavingBoth() async {
        let store = Store()
        let model = snippetModel("Hi {{input:name}}", pinned: true, store: store)
        model.draft = "Hello {{input:name}}"

        await model.focusMoved(text: true)?.value
        model.focusMoved(text: false)
        await model.focusMoved(questions: true)?.value
        #expect(store.sent.isEmpty)

        await model.focusMoved(questions: false)?.value
        #expect(store.sent == ["Hello {{input:name}}"])
    }

    @Test("a question row that gains focus a moment after another lost it saves nothing")
    func whenFocusMovesBetweenQuestionRowsAcrossATurn_thenNothingSaves() async throws {
        let store = Store()
        let model = snippetModel("Hi {{input:name}}", pinned: true, store: store)
        model.focusMoved(questions: true)
        model.draft = "Hello {{input:name}}"

        let pending = model.focusMoved(questions: false)
        try await Task.sleep(for: .milliseconds(20))
        model.focusMoved(questions: true)
        await pending?.value

        #expect(store.sent.isEmpty)
    }

    @Test("closing the window (the cover's Close, the lock) closes it")
    func whenClosed_thenTheWindowCloses() {
        var closed = false
        let model = model("words", store: Store()) { closed = true }

        model.close()

        #expect(closed)
    }
}
