// SPDX-License-Identifier: MIT
import Testing
@testable import PestoCore

@Suite("What a tap on an iPhone or iPad card does")
struct CardTapTests {
    @Test("with Copy chosen a tap copies every kind of clip, hidden or not", arguments: ClipboardType.allCases)
    func whenCopyIsChosen_thenEveryTapCopies(type: ClipboardType) {
        for isSecret in [false, true] {
            for isConcealed in [false, true] {
                #expect(CardTap.route(
                    .copy, isSelecting: false, type: type, isSecret: isSecret, isConcealed: isConcealed
                ) == .copy)
            }
        }
    }

    @Test("with Open chosen only a picture anyone may see opens in Preview", arguments: ClipboardType.allCases)
    func whenOpenIsChosen_thenOnlyAnOpenPictureIsPreviewed(type: ClipboardType) {
        for isSecret in [false, true] {
            for isConcealed in [false, true] {
                let expected: CardTap = type == .image && !isSecret && !isConcealed ? .preview : .details
                #expect(CardTap.route(
                    .open, isSelecting: false, type: type, isSecret: isSecret, isConcealed: isConcealed
                ) == expected)
            }
        }
    }

    @Test("a secret picture that is shown opens in Details, because Preview never shows a secret")
    func whenAShownSecretPictureIsTapped_thenItOpensInDetails() {
        #expect(CardTap.route(
            .open, isSelecting: false, type: .image, isSecret: true, isConcealed: false
        ) == .details)
    }

    @Test("while selecting, a tap only selects, whatever the setting says", arguments: CardTapAction.allCases)
    func whenSelecting_thenATapSelects(action: CardTapAction) {
        for type in ClipboardType.allCases {
            #expect(CardTap.route(
                action, isSelecting: true, type: type, isSecret: false, isConcealed: false
            ) == .toggleSelection)
        }
    }

    @Test("a tap copies until the person chooses otherwise, and an unknown stored value copies")
    func whenNothingValidIsStored_thenATapCopies() {
        #expect(CardTapAction(stored: Setting.cardTapAction.defaultValue) == .copy)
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
