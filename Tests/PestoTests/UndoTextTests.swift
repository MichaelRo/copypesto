// SPDX-License-Identifier: MIT
import PestoCore
import Testing
@testable import Pesto

@Suite("The words for Undo and Redo")
struct UndoTextTests {
    private let labels: [UndoLabel] = [
        .deleteClips(1), .deleteClips(3), .deleteCollection("Work"), .createCollection("Work"),
        .editCollection("Work"), .duplicateCollection("Work copy"), .reorderCollections, .importCollection("Work"),
        .addClips(.snippet, 1), .addClips(.snippet, 4), .addClips(.imported, 2), .editSnippet, .editText,
        .changeClip(.title), .changeClip(.note), .changeClip(.tags), .changeClip(.icon), .changeClip(.collection),
        .changeClip(.pinned), .changeClip(.shortcut), .changeClip(.sensitive), .changeClip(.expiry),
        .changeClip(.order), .treatAsSecret(1), .treatAsSecret(2), .notASecret
    ]

    @Test("every kind of action has a sentence, a menu title and a spoken result")
    func whenAnyLabel_thenEveryTextIsFilledIn() {
        for label in labels {
            #expect(!UndoText.action(label).isEmpty, "\(label)")
            #expect(UndoText.menuTitle(undo: label).hasPrefix("Undo "), "\(label)")
            #expect(UndoText.menuTitle(redo: label).hasPrefix("Redo "), "\(label)")
            #expect(!UndoText.done(UndoOutcome(label: label, direction: .undone)).isEmpty, "\(label)")
        }
    }

    @Test("a collection's name is in what is said about it")
    func whenACollectionChanged_thenItsNameIsSpoken() {
        #expect(UndoText.action(.createCollection("Work")).contains("Work"))
        #expect(UndoText.menuTitle(undo: .deleteCollection("Work")).contains("Work"))
    }

    @Test("Treat as Secret on a selection counts what it hid")
    func whenSeveralWereTreatedAsSecret_thenTheSentenceCountsThem() {
        #expect(UndoText.action(.treatAsSecret(1)) == "Hid the clip as a secret")
        #expect(UndoText.action(.treatAsSecret(3)) == "Hid 3 clips as secrets")
        #expect(UndoText.menuTitle(undo: .treatAsSecret(3)) == "Undo Treat as Secret")
    }

    @Test("a text edit reads like the menu item that made it")
    func whenTextEdited_thenTheWordsMatchEditText() {
        #expect(UndoText.action(.editText) == "Changed the text")
        #expect(UndoText.menuTitle(undo: .editText) == "Undo Edit Text")
        #expect(UndoText.done(UndoOutcome(label: .editText, direction: .undone)) == "Undone: Edit Text")
    }

    @Test("with nothing to undo the menu says only Undo")
    func whenNothingToUndo_thenPlainTitles() {
        #expect(UndoText.menuTitle(undo: nil) == "Undo")
        #expect(UndoText.menuTitle(redo: nil) == "Redo")
    }
}
