// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore

@Suite("The clip menu on a selection of several")
struct CardMenuSelectionTests {
    private func facts(_ type: ClipboardType, text: Bool) -> CardMenuFacts {
        var facts = CardMenuFacts(platform: .mac, type: type)
        facts.selectionCount = 3
        facts.selectionIsText = text
        facts.canEditText = true
        facts.hasOpenableLink = true
        facts.hasRecognizedText = true
        return facts
    }

    @Test("it offers only what acts on every selected clip")
    func whenSeveralTexts_thenOnlyBulkEntries() {
        var texts = facts(.text, text: true)
        texts.selectionCanBeMarked = true
        texts.selectionCanBeSecret = true
        texts.reveal = .canHide

        #expect(CardMenuModel.layout(for: texts).groups == [
            [.pasteAll, .pasteOneByOne, .copy],
            [.hideAgain],
            [.pin, .moveToCollection, .mark, .setExpiry],
            [.privacy],
            [.delete]
        ])
        #expect(CardMenuModel.privacyEntries(texts) == [.markSensitive, .secretChoice])
        #expect(CardMenuModel.shortcut(of: .pasteAll, in: texts) == .commandP)
        #expect(CardMenuModel.shortcut(of: .pasteOneByOne, in: texts) == .shiftCommandP)
        #expect(CardMenuModel.shortcut(of: .hideAgain, in: texts) == .commandE)
    }

    @Test("a selection that holds a picture cannot be joined, whichever card was clicked", arguments: [
        ClipboardType.text, .image
    ])
    func whenNotAllText_thenNoJoin(type: ClipboardType) {
        #expect(CardMenuModel.layout(for: facts(type, text: false)).groups.first == [.pasteOneByOne])
    }

    @Test("Show is offered for the selection whether or not the clicked card is covered", arguments: [true, false])
    func whenSomethingIsHidden_thenShow(isCovered: Bool) {
        var hidden = facts(.text, text: true)
        hidden.isCovered = isCovered
        hidden.reveal = .canShow

        #expect(CardMenuModel.layout(for: hidden).groups.contains([.show]))
    }

    @Test("no entry has a bare Return: the menu would run it in place of the highlighted row")
    func whenAnyEntry_thenPasteHasNoKey() {
        for type in ClipboardType.allCases {
            #expect(CardMenuModel.shortcut(of: .paste, in: CardMenuFacts(platform: .mac, type: type)) == nil)
        }
    }
}
