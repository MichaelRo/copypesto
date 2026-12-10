// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore
@testable import PestoMobile

@Suite("The detail names the clip above it and edits everything in place, with no mode to switch (ADR 0117)")
@MainActor
struct ClipDetailEditingTests {
    @Test("the title comes first, then the clip's card, then its collection and tags, its note and similar clips")
    func whenLaidOut_thenTitleIsAboveTheContent() {
        let sections = ClipDetailLayout.sections

        #expect(sections == [.title, .content, .chips, .note, .similar])
        #expect(sections.firstIndex(of: .title) == 0, "a title names the clip, so it comes before the content")
    }

    @Test("an editable text is typed into where it is shown; a picture or a covered clip is only shown")
    func whenKindsCompared_thenOnlyEditableTextIsAnEditor() {
        #expect(DetailTextMode.make(canEdit: true, text: "Packing list") == .inPlace)
        #expect(DetailTextMode.make(canEdit: false, text: "Packing list") == .readOnly)
        #expect(DetailTextMode.make(canEdit: true, text: nil) == .readOnly)
    }

    @Test("a text too long to lay out whole is edited only on request, so opening it stays fast")
    func whenTextIsOverTheLimit_thenEditingIsOnRequest() {
        let long = String(repeating: "a", count: DetailText.characterLimit + 1)

        #expect(DetailTextMode.make(canEdit: true, text: long) == .onRequest)
        #expect(DetailTextMode.make(canEdit: false, text: long) == .readOnly)
    }

    @Test("typing in the card starts a draft only when the text changes, over the text it started from")
    func whenTyped_thenADraftStartsOverTheShownRevision() {
        let model = LibraryModel()
        let id = UUID()
        model.open(id)

        model.type("Packing list", in: id, original: "Packing list", revision: "r1")
        #expect(model.textEdit == nil, "an unchanged text opens no draft")

        model.type("Packing list!", in: id, original: "Packing list", revision: "r1")
        #expect(model.textEdit == LibraryModel.TextEditSession(
            clipID: id, revision: "r1", original: "Packing list", draft: "Packing list!"
        ))

        model.type("Packing list!!", in: id, original: "ignored once a draft runs", revision: "r9")
        #expect(model.textEdit?.original == "Packing list")
        #expect(model.textEdit?.revision == "r1")
        #expect(model.textEdit?.draft == "Packing list!!")
    }

    @Test("moving to the title saves the text and the detail stays open with the card still editable")
    func whenFocusMovesToTheTitle_thenTextIsSavedAndEditingContinues() async throws {
        let library = try await MobileTestLibrary()
        let item = try await library.add("first words")
        let model = LibraryModel()
        library.state.connectTextEdits(to: model)
        model.open(item.id)

        model.type("second words", in: item.id, original: "first words", revision: item.contentHash)
        model.finishTextEdit()
        await library.state.pendingTextEditSave?.value
        try await library.refreshed()

        let saved = try #require(library.store.item(for: item.id))
        #expect(saved.displayPreviewText == "second words")
        #expect(model.openClipID == item.id)
        #expect(library.state.undoOffer == .editText)

        model.type("third words", in: item.id, original: "second words", revision: saved.contentHash)
        #expect(model.textEdit?.revision == saved.contentHash, "the next draft starts over the saved text")
    }

    @Test("moving from the text to a question's field and back saves nothing; leaving both saves once (ADR 0120)")
    func whenFocusMovesBetweenTextAndQuestions_thenOnlyLeavingBothSaves() async throws {
        let model = LibraryModel()
        var saves: [String] = []
        model.saveTextEdit = { saves.append($0.draft) }
        let id = UUID()
        model.open(id)
        model.type("Hi {{input:Name}}!", in: id, original: "Hi {{input:Name}}", revision: "r1")

        model.editingFocus("text", true)
        model.editingFocus("text", false)
        try await Task.sleep(for: .milliseconds(20))
        model.editingFocus("question-1", true)
        try await Task.sleep(for: LibraryModel.focusSettling * 2)
        #expect(saves.isEmpty, "focus moved inside the snippet: no save")

        model.editingFocus("question-1", false)
        model.editingFocus("text", true)
        try await Task.sleep(for: LibraryModel.focusSettling * 2)
        #expect(saves.isEmpty)

        model.editingFocus("text", false)
        try await Task.sleep(for: LibraryModel.focusSettling * 2)
        #expect(saves == ["Hi {{input:Name}}!"])
    }

    @Test("Make Question hands the draft over, so leaving the text afterwards saves nothing again")
    func whenDraftHandedOver_thenLeavingDoesNotSave() async throws {
        let model = LibraryModel()
        var saves = 0
        model.saveTextEdit = { _ in saves += 1 }
        let id = UUID()
        model.open(id)
        model.editingFocus("text", true)
        model.type("Hello Ana", in: id, original: "Hello", revision: "r1")

        model.handOverTextEdit()
        model.editingFocus("text", false)
        try await Task.sleep(for: LibraryModel.focusSettling * 2)

        #expect(saves == 0)
        #expect(model.textEdit == nil)
    }

    @Test("a draft typed into another clip's card is not mixed with the open one")
    func whenTypedForAnotherClip_thenTheOldDraftIsSavedFirst() {
        let model = LibraryModel()
        var saved: [LibraryModel.TextEditSession] = []
        model.saveTextEdit = { saved.append($0) }
        let first = UUID()
        let second = UUID()
        model.open(first)
        model.type("one!", in: first, original: "one", revision: "a")

        model.type("two!", in: second, original: "two", revision: "b")

        #expect(saved.map(\.draft) == ["one!"])
        #expect(model.textEdit?.clipID == second)
    }

    @Test("the card menu's Edit Text opens the detail with its text asked to take the cursor, and the lock drops it")
    func whenEditTextChosen_thenTheDetailOpensForTyping() {
        let model = LibraryModel()
        let id = UUID()

        model.openForTyping(id)
        #expect(model.openClipID == id)
        #expect(model.textFocusRequest == id)
        #expect(model.textEdit == nil, "no draft until something is typed")

        model.closeEverything()
        #expect(model.textFocusRequest == nil)
    }

    @Test("a tag typed with # is kept without it, once, and a chip's Remove Tag takes it off")
    func whenTagsAddedAndRemoved_thenTheyAreCleanAndKeptOnce() {
        var draft = ClipDetailsDraft(title: nil, note: nil, tags: ["trip"])

        draft.addTags("#genoa, Trip")
        #expect(draft.cleanTags == ["trip", "genoa"])

        draft.removeTag("TRIP")
        #expect(draft.cleanTags == ["genoa"])
    }

    @Test("the card's foot says where the clip came from, when and how long, and leaves the collection to its chip")
    func whenFootDrawn_thenItCarriesTheFactsOnceWithoutTheCollection() async throws {
        let library = try await MobileTestLibrary()
        let item = try await library.add("Packing list for Genoa")

        let foot = ClipDetailFoot.text(for: item, isShown: true, locale: Locale(identifier: "en_US"))

        #expect(foot.contains("22 characters"))
        #expect(!foot.contains("In "))
        let date = ClipFacts.text(for: .copied(item.copiedAt), locale: Locale(identifier: "en_US"))
        #expect(foot.contains(date))
    }
}
