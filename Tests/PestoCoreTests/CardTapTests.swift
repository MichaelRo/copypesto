// SPDX-License-Identifier: MIT
import Testing
@testable import PestoCore

@Suite("What a tap on an iPhone or iPad card does")
struct CardTapTests {
    @Test("a tap does what was chosen, and while selecting it only selects")
    func whenTapped_thenTheChoiceDecides() {
        #expect(CardTap.route(.copy, isSelecting: false) == .copy)
        #expect(CardTap.route(.open, isSelecting: false) == .details)
        for action in CardTapAction.allCases {
            #expect(CardTap.route(action, isSelecting: true) == .toggleSelection)
        }
    }

    @Test("a tap copies until the person chooses otherwise, and an unknown stored value copies")
    func whenNothingValidIsStored_thenATapCopies() {
        #expect(CardTapAction(stored: Setting.cardTapAction.defaultValue) == .open)
        #expect(CardTapAction(stored: "open") == .open)
        #expect(CardTapAction(stored: "somethingNewer") == .copy)
        #expect(Setting.allNames.contains(Setting.cardTapAction.name))
    }

    @Test("only Open gives a card its Copy button, and never a file's or one being selected")
    func whenTapsOpen_thenCardsButFilesGetACopyButton() {
        for type in ClipboardType.allCases {
            #expect(CardTapAction.open.showsCopyButton(isSelecting: false, type: type) == (type != .file), "\(type)")
            #expect(!CardTapAction.open.showsCopyButton(isSelecting: true, type: type))
            #expect(!CardTapAction.copy.showsCopyButton(isSelecting: false, type: type))
        }
    }
}
