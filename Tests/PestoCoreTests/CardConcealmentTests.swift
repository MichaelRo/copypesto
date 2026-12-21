// SPDX-License-Identifier: MIT
import Testing
@testable import PestoCore

@Suite("What a covered card still lets out")
struct CardConcealmentTests {
    @Test("an ordinary card offers everything")
    func ordinary() {
        let card = CardConcealment(screenShareBlur: false, sensitiveBlur: false)
        #expect(!card.isConcealed)
        #expect(card.allowsHoverDetail && card.allowsQuickLook && card.allowsAIActions && card.allowsDrag)
    }

    @Test("a card covered for screen sharing shows nothing of itself in a second window, a drag or an AI answer")
    func screenShare() {
        let card = CardConcealment(screenShareBlur: true, sensitiveBlur: false)
        #expect(card.isConcealed)
        #expect(!card.allowsHoverDetail && !card.allowsQuickLook && !card.allowsAIActions && !card.allowsDrag)
    }

    @Test("a sensitive card hides previews/hover/AI until shown, while still allowing drag")
    func sensitive() {
        let card = CardConcealment(screenShareBlur: false, sensitiveBlur: true)
        #expect(card.isConcealed)
        #expect(!card.allowsHoverDetail && !card.allowsQuickLook && !card.allowsAIActions && card.allowsDrag)
    }

    @Test("either cover is enough")
    func either() {
        #expect(CardConcealment(screenShareBlur: true, sensitiveBlur: true).isConcealed)
    }

    @Test("a masked secret hides previews/hover/AI until shown, while still allowing drag when not screen-sharing")
    func maskedSecretNotShown() {
        let card = CardConcealment(screenShareBlur: false, nsfwBlurred: false, maskedSecret: true, secretShown: false)

        #expect(card.isConcealed)
        #expect(!card.allowsHoverDetail && !card.allowsQuickLook && !card.allowsAIActions && card.allowsDrag)
    }

    @Test("a masked secret that is being shown can be dragged, and is covered again when it hides")
    func maskedSecretShown() {
        let shown = CardConcealment(screenShareBlur: false, nsfwBlurred: false, maskedSecret: true, secretShown: true)
        let hidden = CardConcealment(screenShareBlur: false, nsfwBlurred: false, maskedSecret: true, secretShown: false)

        #expect(!shown.isConcealed)
        #expect(hidden.isConcealed)
    }

    @Test("a card with no secret is not covered by the secret rule")
    func noSecret() {
        let card = CardConcealment(screenShareBlur: false, nsfwBlurred: false, maskedSecret: false, secretShown: false)

        #expect(!card.isConcealed)
    }

    @Test("screen sharing still covers a shown secret")
    func screenShareOverridesAShownSecret() {
        let card = CardConcealment(screenShareBlur: true, nsfwBlurred: false, maskedSecret: true, secretShown: true)

        #expect(card.isConcealed)
    }

    @Test("a clip that has not been judged yet hands out nothing, so a picture cannot leak before it is checked")
    func pendingAnalysis() {
        let card = CardConcealment(
            screenShareBlur: false, nsfwBlurred: false, maskedSecret: false, secretShown: false, pendingAnalysis: true
        )

        #expect(card.isConcealed)
        #expect(!card.allowsHoverDetail && !card.allowsQuickLook && !card.allowsAIActions && !card.allowsDrag)
    }

    @Test("Decode is offered on a masked secret that has not been shown")
    func decodeOnMaskedSecret() {
        let card = CardConcealment(screenShareBlur: false, nsfwBlurred: false, maskedSecret: true, secretShown: false)
        #expect(card.allowsDecode)
    }

    @Test("Decode is not offered under a screen share or Hide Clip Contents, even when the secret is masked")
    func decodeNotUnderScreenShare() {
        let card = CardConcealment(screenShareBlur: true, nsfwBlurred: false, maskedSecret: true, secretShown: false)
        #expect(!card.allowsDecode)
    }

    @Test("Decode is not offered on a card covered by the content filter or a pending analysis")
    func decodeNotUnderOtherCovers() {
        #expect(!CardConcealment(screenShareBlur: false, nsfwBlurred: true, maskedSecret: true, secretShown: false)
            .allowsDecode)
        #expect(!CardConcealment(
            screenShareBlur: false, nsfwBlurred: false, maskedSecret: true, secretShown: false, pendingAnalysis: true
        ).allowsDecode)
    }

    @Test("the plain initializer never offers Decode")
    func decodeNotFromPlainInit() {
        #expect(!CardConcealment(screenShareBlur: false, sensitiveBlur: true).allowsDecode)
        #expect(!CardConcealment(screenShareBlur: false, sensitiveBlur: false).allowsDecode)
    }

    @Test("masked secrets keep their foot glow; NSFW, screen-share, and pending covers suppress it")
    func footGlowPolicy() {
        let maskedSecret = CardConcealment(
            screenShareBlur: false, nsfwBlurred: false, maskedSecret: true, secretShown: false
        )
        let nsfw = CardConcealment(
            screenShareBlur: false, nsfwBlurred: true, maskedSecret: false, secretShown: false
        )
        let screenShare = CardConcealment(
            screenShareBlur: true, nsfwBlurred: false, maskedSecret: true, secretShown: false
        )
        let pending = CardConcealment(
            screenShareBlur: false, nsfwBlurred: false, maskedSecret: false, secretShown: false, pendingAnalysis: true
        )
        #expect(maskedSecret.allowsFootGlow)
        #expect(!nsfw.allowsFootGlow)
        #expect(!screenShare.allowsFootGlow)
        #expect(!pending.allowsFootGlow)
    }

    @Test("a picture whose text is not read waits behind the cover only while the content filter looks at pictures")
    func whenPictureIsPending_thenItWaitsOnlyWhileFiltering() {
        for (mode, waits) in [(NSFWMode.blur, true), (.hide, true), (.show, false)] {
            #expect(CardConcealment.waitsForVerdict(
                type: .image, analysisPending: true, nsfwMode: mode, readsPictureText: false
            ) == waits)
        }
    }

    @Test("a large text waits for its verdict in every mode, and a judged clip never waits")
    func whenTextIsPending_thenItAlwaysWaits() {
        for mode in NSFWMode.allCases {
            #expect(CardConcealment.waitsForVerdict(type: .text, analysisPending: true, nsfwMode: mode))
            #expect(!CardConcealment.waitsForVerdict(type: .image, analysisPending: false, nsfwMode: mode))
            #expect(!CardConcealment.waitsForVerdict(type: .text, analysisPending: false, nsfwMode: mode))
        }
    }

    @Test("item-based factory covers secrets (including unknown raw values), NSFW, screen-share, and pending verdicts")
    func whenBuiltFromItem_thenAllSurfacesFollowSharedRules() {
        func makeItem(
            type: ClipboardType = .text, preview: String = "x", sensitivity: SensitivityCategory? = nil
        )
        -> ClipboardItem {
            ClipboardItem(
                type: type, previewText: preview, sensitivity: sensitivity,
                contentHash: "h-\(preview)", byteSize: 4, deviceID: "dev", sequenceNumber: 1
            )
        }

        let secret = makeItem(preview: "masked", sensitivity: .apiKey)
        #expect(CardConcealment(item: secret, nsfwMode: .show).isConcealed)
        #expect(!CardConcealment(item: secret, nsfwMode: .show, secretShown: true).isConcealed)
        #expect(CardConcealment(item: secret, nsfwMode: .show, screenShare: true, secretShown: true).isConcealed)

        // Unknown future sensitivity raw values still stay concealed via `sensitivityRaw != nil`.
        let unknownSecret = makeItem(preview: "future")
        unknownSecret.sensitivityRaw = "futureCategory"
        #expect(CardConcealment(item: unknownSecret, nsfwMode: .show).isConcealed)
        #expect(CardConcealment.forOutsideExit(item: unknownSecret, nsfwMode: .show).isConcealed)

        let nsfw = makeItem(type: .image, preview: "")
        nsfw.isNSFW = true
        #expect(CardConcealment(item: nsfw, nsfwMode: .blur, readsPictureText: false).isConcealed)
        #expect(!CardConcealment(item: nsfw, nsfwMode: .blur, nsfwShown: true, readsPictureText: false).isConcealed)
        #expect(CardConcealment.forOutsideExit(item: nsfw, nsfwMode: .blur).isConcealed)

        // Pending image: interactive surfaces follow waitsForVerdict, while outside-exit always holds pending clips.
        let pendingImage = makeItem(type: .image, preview: "")
        pendingImage.analysisPending = true
        #expect(!CardConcealment(item: pendingImage, nsfwMode: .show, readsPictureText: false).isConcealed)
        #expect(CardConcealment(item: pendingImage, nsfwMode: .show, readsPictureText: true).isConcealed)
        #expect(CardConcealment.forOutsideExit(item: pendingImage, nsfwMode: .show).isConcealed)
    }
}
