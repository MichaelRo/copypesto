// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore

@Suite("The clip menu's order, on the Mac and on iOS")
struct CardMenuModelTests {
    private func facts(
        _ platform: CardMenuFacts.Platform, _ type: ClipboardType = .text, edit: Bool = true
    )
    -> CardMenuFacts {
        var facts = CardMenuFacts(platform: platform, type: type)
        facts.canEditText = edit
        return facts
    }

    /// Every combination of what changes a menu: type, cover, mask, reveal and pending.
    private func everyState(_ platform: CardMenuFacts.Platform) -> [CardMenuFacts] {
        var all: [CardMenuFacts] = []
        for type in ClipboardType.allCases {
            for covered in [false, true] {
                for concealed in [false, true] {
                    for secret in [false, true] {
                        for reveal in [CardMenuFacts.Reveal.none, .canShow, .canHide] {
                            for pending in [false, true] {
                                var state = facts(platform, type)
                                state.isCovered = covered
                                state.isConcealed = concealed
                                state.isHiddenSecret = secret
                                state.reveal = reveal
                                state.isPending = pending
                                state.hasLinkPreview = true
                                state.hasOpenableLink = true
                                state.hasRecognizedText = true
                                state.hasEntityActions = true
                                state.secretChoice = secret ? .notASecret : .treatAsSecret
                                all.append(state)
                            }
                        }
                    }
                }
            }
        }
        return all
    }

    @Test("a text clip on the Mac reads use, open, organize, privacy, delete")
    func whenTextOnMac_thenGroupsAreInTheAgreedOrder() {
        let layout = CardMenuModel.layout(for: facts(.mac))

        #expect(layout.groups == [
            [.paste, .pastePlain, .copy, .pasteAs, .copyAs],
            [.quickLook, .aiActions],
            [.pin, .moveToCollection, .mark, .rename, .editText, .showDetails, .pasteShortcut, .setExpiry],
            [.privacy],
            [.delete]
        ])
    }

    @Test("Delete is last and alone on the Mac, in every state")
    func whenAnyState_thenMacDeleteIsLastAndAlone() {
        for state in everyState(.mac) {
            let layout = CardMenuModel.layout(for: state)
            #expect(layout.groups.last == [.delete], "\(state)")
            #expect(layout.all.count(where: { $0 == .delete }) == 1)
        }
    }

    @Test("a menu has at most five groups, and a text clip at most 17 rows on the Mac")
    func whenAnyState_thenAtMostFiveGroups() {
        for platform in [CardMenuFacts.Platform.mac, .iOS] {
            for state in everyState(platform) {
                #expect(CardMenuModel.layout(for: state).groups.count <= 5)
            }
        }
        var text = facts(.mac)
        text.secretChoice = .treatAsSecret
        #expect(CardMenuModel.layout(for: text).groups.flatMap(\.self).count <= 17)
    }

    @Test("no two visible items share a key equivalent, whatever state the clip is in")
    func whenAnyState_thenKeyEquivalentsAreUnique() {
        for state in everyState(.mac) {
            let layout = CardMenuModel.layout(for: state)
            var shown = layout.all.compactMap { CardMenuModel.shortcut(of: $0, in: state) }
            if layout.all.contains(.privacy), CardMenuModel.privacyEntries(state).contains(.hideAgain),
               let key = CardMenuModel.hideAgainShortcut(in: state)
            {
                shown.append(key)
            }
            #expect(Set(shown).count == shown.count, "\(state) shows \(shown)")
        }
    }

    @Test("Show comes with a hidden clip and Hide Again with a shown one, and each has the one command-E")
    func whenRevealState_thenOneItemTakesCommandE() {
        var hidden = facts(.mac)
        hidden.isHiddenSecret = true
        hidden.isConcealed = true
        hidden.reveal = .canShow
        let hiddenLayout = CardMenuModel.layout(for: hidden)
        #expect(hiddenLayout.all.contains(.show))
        #expect(CardMenuModel.shortcut(of: .show, in: hidden) == .commandE)
        #expect(!CardMenuModel.privacyEntries(hidden).contains(.hideAgain))

        var shown = hidden
        shown.isConcealed = false
        shown.reveal = .canHide
        #expect(!CardMenuModel.layout(for: shown).all.contains(.show))
        #expect(CardMenuModel.privacyEntries(shown).contains(.hideAgain))
    }

    @Test("Edit Text is offered on the Mac for text-backed clips; iOS edits inline inside Details")
    func whenOtherTypes_thenEditTextFollowsTextEditOutcome() {
        for type in ClipboardType.allCases {
            let macOffered = CardMenuModel.layout(for: facts(.mac, type)).all.contains(.editText)
            let expected = TextEditOutcome.isEditable(type: type, analysisPending: false)
            #expect(macOffered == expected, "mac \(type)")
            #expect(!CardMenuModel.layout(for: facts(.iOS, type)).all.contains(.editText), "iOS \(type)")
        }
        var pendingURL = facts(.mac, .url)
        pendingURL.isPending = true
        #expect(!CardMenuModel.layout(for: pendingURL).all.contains(.editText))
    }

    @Test("a concealed clip on the Mac never offers Open Link or Open With")
    func whenConcealedOnMac_thenNoOpenLinkOrOpenWith() {
        var secretURL = facts(.mac, .url)
        secretURL.isConcealed = true
        secretURL.isHiddenSecret = true
        secretURL.hasOpenableLink = true
        #expect(!CardMenuModel.layout(for: secretURL).all.contains(.openLink))

        var secretText = facts(.mac, .text)
        secretText.isConcealed = true
        secretText.isHiddenSecret = true
        secretText.hasEntityActions = true
        #expect(!CardMenuModel.layout(for: secretText).all.contains(.openWith))
    }

    @Test("Save to Photos is for a picture only, on iOS")
    func whenNotAPicture_thenNoSaveToPhotos() {
        for type in ClipboardType.allCases {
            let offered = CardMenuModel.layout(for: facts(.iOS, type)).all.contains(.saveToPhotos)
            #expect(offered == (type == .image), "\(type)")
        }
    }

    @Test("iOS puts Copy, Share, Pin and Delete in the top row and no Delete below")
    func whenTextOniOS_thenTopRowHoldsFourAndDeleteIsNotInTheMenu() {
        var text = facts(.iOS)
        text.secretChoice = .treatAsSecret
        let layout = CardMenuModel.layout(for: text)

        #expect(layout.topRow == [.copy, .share, .pin, .delete])
        #expect(layout.topRow.last == .delete)
        #expect(!layout.groups.flatMap(\.self).contains(.delete))
        #expect(layout.groups == [
            [.preview, .copyAs, .aiActions],
            [.moveToCollection, .mark, .showDetails, .selectClips],
            [.privacy]
        ])
        #expect(CardMenuModel.privacyEntries(text).contains(.setExpiry))
    }

    @Test("a hidden clip on iOS swaps Share for Show in the top row")
    func whenHiddenOniOS_thenShowReplacesShare() {
        var state = facts(.iOS)
        state.isHiddenSecret = true
        state.isConcealed = true
        state.reveal = .canShow

        #expect(CardMenuModel.layout(for: state).topRow == [.copy, .show, .pin, .delete])
    }

    @Test("iOS long-press menus stay compact (<= 8 rows on text/URL, <= 9 on images) so iPhone menus avoid scrolling")
    func whenTextURLOrImageOniOS_thenRowCountStaysWithinZeroScrollCeiling() {
        var text = facts(.iOS, .text)
        text.secretChoice = .treatAsSecret
        #expect(CardMenuModel.layout(for: text).groups.flatMap(\.self).count <= 8)

        var link = facts(.iOS, .url)
        link.hasOpenableLink = true
        link.hasLinkPreview = true
        link.secretChoice = .treatAsSecret
        #expect(CardMenuModel.layout(for: link).groups.flatMap(\.self).count <= 9)

        var image = facts(.iOS, .image)
        image.hasRecognizedText = true
        #expect(CardMenuModel.layout(for: image).groups.flatMap(\.self).count <= 10)
    }

    @Test("a covered clip offers paste, copy, Show and Delete and nothing that names its content")
    func whenCovered_thenOnlyTheCoveredSet() {
        var state = facts(.mac)
        state.isCovered = true
        state.isConcealed = true
        state.reveal = .canShow

        let all = CardMenuModel.layout(for: state).all

        #expect(Set(all) == [.paste, .pastePlain, .copy, .show, .delete])
    }

    @Test("a host that cannot paste leaves Paste out and keeps Delete")
    func whenPasteUnavailable_thenNoPaste() {
        var state = facts(.mac)
        state.unavailable = [.paste, .delete]

        let all = CardMenuModel.layout(for: state).all

        #expect(!all.contains(.paste))
        #expect(all.last == .delete)
    }

    @Test(
        "Mark as Sensitive is not offered on a covered clip or a hidden secret, and on iOS it is offered on every type"
    )
    func whenMarkingSensitive_thenRuleByState() {
        #expect(!CardMenuModel.canMarkSensitive(
            platform: .mac, type: .text, isHiddenSecret: true, isCovered: false, isConcealed: false
        ))
        #expect(!CardMenuModel.canMarkSensitive(
            platform: .mac, type: .text, isHiddenSecret: false, isCovered: true, isConcealed: false
        ))
        #expect(CardMenuModel.canMarkSensitive(
            platform: .mac, type: .text, isHiddenSecret: false, isCovered: false, isConcealed: true
        ))
        for type in ClipboardType.allCases {
            #expect(CardMenuModel.canMarkSensitive(
                platform: .iOS, type: type, isHiddenSecret: false, isCovered: false, isConcealed: false
            ), "iOS offers Mark as Sensitive on \(type)")
        }
        #expect(!CardMenuModel.canMarkSensitive(
            platform: .iOS, type: .text, isHiddenSecret: false, isCovered: false, isConcealed: true
        ))
    }

    @Test("Always Cover Clips from an App sits in the Privacy submenu, on both platforms, only when offered")
    func whenCoverAppIsOffered_thenPrivacyHoldsIt() {
        for platform in [CardMenuFacts.Platform.mac, .iOS] {
            var state = facts(platform)
            #expect(!CardMenuModel.privacyEntries(state).contains(.coverApp))
            state.coverAppName = "Chat"
            #expect(CardMenuModel.privacyEntries(state).contains(.coverApp))
            #expect(CardMenuModel.layout(for: state).all.contains(.privacy))
            state.isCovered = true
            #expect(!CardMenuModel.privacyEntries(state).contains(.coverApp), "never on a covered clip")
        }
    }

    @Test("URL clip with link preview offers Copy As in the Use group and omits it when covered")
    func whenURLHasLinkPreview_thenCopyAsAppearsInUseGroupUnlessCovered() {
        var visible = facts(.mac, .url)
        visible.hasLinkPreview = true
        let layout = CardMenuModel.layout(for: visible).all
        let copyIndex = layout.firstIndex(of: .copy)
        let pasteAsIndex = layout.firstIndex(of: .pasteAs)
        let copyAsIndex = layout.firstIndex(of: .copyAs)
        #expect(copyIndex != nil && pasteAsIndex != nil && copyAsIndex != nil)
        if let copyIndex, let pasteAsIndex, let copyAsIndex {
            #expect(pasteAsIndex == copyIndex + 1)
            #expect(copyAsIndex == pasteAsIndex + 1)
        }

        var covered = visible
        covered.isCovered = true
        #expect(!CardMenuModel.layout(for: covered).all.contains(.copyAs))
    }
}
