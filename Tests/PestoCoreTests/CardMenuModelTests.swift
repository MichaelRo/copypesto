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
            [.quickLook, .aiActions, .share],
            [.pin, .moveToCollection, .mark, .rename, .showDetails, .pasteShortcut, .setExpiry],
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

    @Test("Show comes with a hidden clip and Hide Again with a shown one in the same Open slot, and each has command-E")
    func whenRevealState_thenOneItemTakesCommandE() {
        var hidden = facts(.mac)
        hidden.isHiddenSecret = true
        hidden.isConcealed = true
        hidden.reveal = .canShow
        let hiddenLayout = CardMenuModel.layout(for: hidden)
        #expect(hiddenLayout.all.contains(.show))
        #expect(!hiddenLayout.all.contains(.hideAgain))
        #expect(CardMenuModel.shortcut(of: .show, in: hidden) == .commandE)
        #expect(!CardMenuModel.privacyEntries(hidden).contains(.hideAgain))

        var shown = hidden
        shown.isConcealed = false
        shown.reveal = .canHide
        let shownLayout = CardMenuModel.layout(for: shown)
        #expect(!shownLayout.all.contains(.show))
        #expect(shownLayout.all.contains(.hideAgain))
        #expect(CardMenuModel.shortcut(of: .hideAgain, in: shown) == .commandE)
        #expect(!CardMenuModel.privacyEntries(shown).contains(.hideAgain))

        var iOSShown = facts(.iOS)
        iOSShown.isHiddenSecret = true
        iOSShown.reveal = .canHide
        #expect(CardMenuModel.privacyEntries(iOSShown).contains(.hideAgain))
    }

    @Test("textEditable gates primary Edit vs Show Details across all clip kinds, with no Option Edit Text alternate")
    func whenOtherTypes_thenEditTextFollowsTextEditOutcome() {
        for type in ClipboardType.allCases {
            let expected = TextEditOutcome.isEditable(type: type, analysisPending: false)
            let macFacts = facts(.mac, type)
            #expect(!CardMenuModel.layout(for: macFacts).all.contains(.editText))
            #expect(CardMenuModel.textEditable(macFacts) == expected, "mac \(type)")
            #expect(
                CardMenuModel.alternate(of: .showDetails, in: macFacts) == nil,
                "mac \(type) has no Option alternate"
            )
            #expect(!CardMenuModel.layout(for: facts(.iOS, type)).all.contains(.editText), "iOS \(type)")
            #expect(CardMenuModel.textEditable(facts(.iOS, type)) == expected, "iOS \(type)")
        }
        var pendingURL = facts(.mac, .url)
        pendingURL.isPending = true
        #expect(!CardMenuModel.textEditable(pendingURL))
        #expect(CardMenuModel.alternate(of: .showDetails, in: pendingURL) == nil)
    }

    @Test("Mac Share is strictly omitted on covered, concealed, hidden-secret, and pending clips")
    func whenMacClipIsProtectedOrPending_thenNoShare() {
        #expect(CardMenuModel.layout(for: facts(.mac, .text)).all.contains(.share))

        let restrictions: [(inout CardMenuFacts) -> Void] = [
            { $0.isCovered = true },
            { $0.isConcealed = true },
            { $0.isHiddenSecret = true },
            { $0.isPending = true }
        ]
        for mutate in restrictions {
            var restricted = facts(.mac, .text)
            mutate(&restricted)
            #expect(!CardMenuModel.layout(for: restricted).all.contains(.share), "\(restricted)")
        }
    }

    @Test("Mac Option alternates expose Copy Plain Text, Paste as File, and Save Image As safely")
    func whenMacAlternatesQueried_thenRespectsTypeAndPrivacy() {
        let text = facts(.mac, .text)
        #expect(CardMenuModel.alternate(of: .copy, in: text) == .copyPlain)
        #expect(CardMenuModel.alternate(of: .paste, in: text) == .pasteAsFile)
        #expect(CardMenuModel.alternate(of: .showDetails, in: text) == nil)
        #expect(CardMenuModel.shortcut(of: .showDetails, in: text) == .commandI)

        let image = facts(.mac, .image)
        #expect(CardMenuModel.alternate(of: .saveImage, in: image) == .saveImageAs)
        #expect(CardMenuModel.alternate(of: .copy, in: image) == nil)
        #expect(CardMenuModel.alternate(of: .showDetails, in: image) == nil)

        var covered = text
        covered.isCovered = true
        covered.isConcealed = true
        #expect(CardMenuModel.alternate(of: .copy, in: covered) == nil)
        #expect(CardMenuModel.alternate(of: .paste, in: covered) == nil)
        #expect(CardMenuModel.alternate(of: .showDetails, in: covered) == nil)

        var secretImage = image
        secretImage.isHiddenSecret = true
        secretImage.isConcealed = true
        #expect(CardMenuModel.alternate(of: .saveImage, in: secretImage) == nil)
        #expect(CardMenuModel.alternate(of: .paste, in: secretImage) == nil)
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
            [.moveToCollection, .mark, .rename, .showDetails, .selectClips],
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

    @Test("a revealed secret or pending clip omits Share on iOS and Save Image on Mac")
    func whenRevealedSecretOrPending_thenShareAndSaveImageAreOmitted() {
        var revealedSecret = facts(.iOS)
        revealedSecret.isHiddenSecret = true
        revealedSecret.isConcealed = false
        revealedSecret.reveal = .canHide
        #expect(!CardMenuModel.layout(for: revealedSecret).topRow.contains(.share))

        var pending = facts(.iOS)
        pending.isPending = true
        #expect(!CardMenuModel.layout(for: pending).topRow.contains(.share))

        var revealedSecretImage = facts(.mac, .image)
        revealedSecretImage.isHiddenSecret = true
        revealedSecretImage.isConcealed = false
        revealedSecretImage.reveal = .canHide
        #expect(!CardMenuModel.layout(for: revealedSecretImage).all.contains(.saveImage))

        var pendingImage = facts(.mac, .image)
        pendingImage.isPending = true
        #expect(!CardMenuModel.layout(for: pendingImage).all.contains(.saveImage))
    }

    @Test("iOS long-press menus stay compact (<= 9 rows on text, <= 10 on URL, <= 11 on images)")
    func whenTextURLOrImageOniOS_thenRowCountStaysWithinZeroScrollCeiling() {
        var text = facts(.iOS, .text)
        text.secretChoice = .treatAsSecret
        #expect(CardMenuModel.layout(for: text).groups.flatMap(\.self).count <= 9)

        var link = facts(.iOS, .url)
        link.hasOpenableLink = true
        link.hasLinkPreview = true
        link.secretChoice = .treatAsSecret
        #expect(CardMenuModel.layout(for: link).groups.flatMap(\.self).count <= 10)

        var image = facts(.iOS, .image)
        image.hasRecognizedText = true
        #expect(CardMenuModel.layout(for: image).groups.flatMap(\.self).count <= 11)
    }

    @Test("Add Title / Rename is offered on sensitive content clips on both Mac and iOS, and omitted when covered")
    func whenSensitiveContentOrCovered_thenRenameMatchesBothPlatforms() {
        for platform in [CardMenuFacts.Platform.mac, .iOS] {
            var sensitive = facts(platform, .text)
            sensitive.isConcealed = true
            sensitive.isCovered = false
            sensitive.reveal = .canShow
            #expect(CardMenuModel.layout(for: sensitive).all.contains(.rename), "\(platform) sensitive offers rename")

            var covered = sensitive
            covered.isCovered = true
            #expect(!CardMenuModel.layout(for: covered).all.contains(.rename), "\(platform) covered omits rename")
        }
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
        "Mark as Sensitive / Not Sensitive matches across Mac and iOS: allowed while blurred, never covered or secret"
    )
    func whenMarkingSensitive_thenRuleByState() {
        for platform in [CardMenuFacts.Platform.mac, .iOS] {
            #expect(!CardMenuModel.canMarkSensitive(
                platform: platform, type: .text, isHiddenSecret: true, isCovered: false, isConcealed: false
            ))
            #expect(!CardMenuModel.canMarkSensitive(
                platform: platform, type: .text, isHiddenSecret: false, isCovered: true, isConcealed: false
            ))
            #expect(!CardMenuModel.canMarkSensitive(
                platform: platform, type: .text, isHiddenSecret: false, isCovered: false, isConcealed: true,
                isPending: true
            ), "\(platform) blocks Mark as Sensitive / Not Sensitive while analysisPending")
            #expect(CardMenuModel.canMarkSensitive(
                platform: platform, type: .text, isHiddenSecret: false, isCovered: false, isConcealed: true
            ), "\(platform) offers Mark as Not Sensitive even while blurred")
            for type in ClipboardType.allCases {
                #expect(CardMenuModel.canMarkSensitive(
                    platform: platform, type: type, isHiddenSecret: false, isCovered: false, isConcealed: false
                ), "\(platform) offers Mark as Sensitive on \(type)")
            }
        }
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
