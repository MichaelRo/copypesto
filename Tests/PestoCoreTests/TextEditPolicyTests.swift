// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore

@Suite("Who may open Edit Text on the Mac, when Save is ready, and what a refusal says")
struct TextEditPolicyTests {
    private let open = CardConcealment(
        screenShareBlur: false,
        nsfwBlurred: false,
        maskedSecret: false,
        secretShown: false
    )

    private func offered(
        _ type: ClipboardType,
        pending: Bool = false,
        hasBlob: Bool = true,
        bytes: Int = 40,
        concealment: CardConcealment? = nil
    )
    -> Bool {
        TextEditPolicy.isOffered(
            type: type, analysisPending: pending, hasBlob: hasBlob, byteSize: bytes, concealment: concealment ?? open
        )
    }

    @Test("text, code, a link and a color are offered; a picture and a file are not")
    func whenKindsDiffer_thenOnlyTextLikeClipsAreOffered() {
        #expect(offered(.text))
        #expect(offered(.code))
        #expect(offered(.url))
        #expect(offered(.color))
        #expect(!offered(.image))
        #expect(!offered(.file))
    }

    @Test("a clip still being judged, or one with no stored text, is not offered")
    func whenPendingOrBlobless_thenNotOffered() {
        #expect(!offered(.text, pending: true))
        #expect(!offered(.text, hasBlob: false))
    }

    @Test("pictures and oversized clips never evaluate hasBlob so they cannot fault external storage")
    func whenNonEditableOrOversized_thenHasBlobIsNotEvaluated() {
        var evaluated = false
        let probe: () -> Bool = {
            evaluated = true
            return true
        }
        let imageOffered = TextEditPolicy.isOffered(
            type: .image, analysisPending: false, hasBlob: probe(), byteSize: 40, concealment: open
        )
        let oversizedOffered = TextEditPolicy.isOffered(
            type: .text,
            analysisPending: false,
            hasBlob: probe(),
            byteSize: TextEditPolicy.maxEditableBytes + 1,
            concealment: open
        )
        #expect(!imageOffered)
        #expect(!oversizedOffered)
        #expect(!evaluated)
    }

    @Test("a text up to the editor's ceiling is offered and one past it is not")
    func whenTextIsLarge_thenTheCeilingDecides() {
        #expect(offered(.text, bytes: TextEditPolicy.maxEditableBytes))
        #expect(!offered(.text, bytes: TextEditPolicy.maxEditableBytes + 1))
    }

    @Test("a masked secret is offered only while it is shown")
    func whenSecretIsMasked_thenOnlyShowOpensTheEditor() {
        let masked = CardConcealment(screenShareBlur: false, nsfwBlurred: false, maskedSecret: true, secretShown: false)
        let shown = CardConcealment(screenShareBlur: false, nsfwBlurred: false, maskedSecret: true, secretShown: true)
        #expect(!offered(.text, concealment: masked))
        #expect(offered(.text, concealment: shown))
    }

    @Test("a card covered for a screen share or by the content filter offers nothing")
    func whenCovered_thenNotOffered() {
        let shared = CardConcealment(screenShareBlur: true, nsfwBlurred: false, maskedSecret: true, secretShown: true)
        let blurred = CardConcealment(
            screenShareBlur: false,
            nsfwBlurred: true,
            maskedSecret: false,
            secretShown: false
        )
        #expect(!offered(.text, concealment: shared))
        #expect(!offered(.url, concealment: blurred))
        #expect(!CardMenuItem.editText.isOffered(covered: true))
    }

    @Test("Save is ready only for a changed text that is not blank")
    func whenDraftChanges_thenSaveFollowsIt() {
        #expect(!TextEditPolicy.canSave(original: "same", draft: "same"))
        #expect(!TextEditPolicy.canSave(original: "same", draft: " \n\t"))
        #expect(!TextEditPolicy.canSave(original: "same", draft: ""))
        #expect(TextEditPolicy.canSave(original: "same", draft: "same."))
    }

    @Test("each refusal is said in plain words; a save and an unchanged text close the editor")
    func whenOutcomeArrives_thenTheResultSaysWhatHappened() {
        #expect(TextEditPolicy.result(for: .saved) == .saved)
        #expect(TextEditPolicy.result(for: .unchanged) == .unchanged)
        #expect(TextEditPolicy.result(for: .empty) == .refused("A clip can\u{2019}t be empty."))
        #expect(TextEditPolicy.result(for: .missing) == .refused("This clip can\u{2019}t be edited."))
        #expect(TextEditPolicy.result(for: .notText) == .refused("This clip can\u{2019}t be edited."))
        #expect(TextEditSaveResult.saved.closesEditor)
        #expect(TextEditSaveResult.unchanged.closesEditor)
        #expect(!TextEditSaveResult.refused("x").closesEditor)
    }

    @Test("a locked history and a failed save have their own words")
    func whenLockedOrFailed_thenTheMessageSaysWhatToDo() {
        #expect(TextEditPolicy.lockedMessage == "Your history is locked. Unlock it, then save again.")
        #expect(TextEditPolicy.failedMessage == "Couldn\u{2019}t save the change.")
    }

    @Test("Make Snippet is offered for visible text and code, never a secret, a pending clip or a snippet")
    func whenClipDiffers_thenMakeSnippetIsOfferedOnlyForPlainText() {
        func offers(
            _ type: ClipboardType, pending: Bool = false, secret: Bool = false, snippet: Bool = false,
            concealment: CardConcealment? = nil
        )
        -> Bool {
            TextEditPolicy.offersMakeSnippet(
                type: type, analysisPending: pending, isSecret: secret, isSnippet: snippet,
                concealment: concealment ?? open
            )
        }
        #expect(offers(.text))
        #expect(offers(.code))
        #expect(!offers(.url))
        #expect(!offers(.image))
        #expect(!offers(.text, pending: true))
        #expect(!offers(.text, secret: true))
        #expect(!offers(.text, snippet: true))
        #expect(!offers(.text, concealment: CardConcealment(
            screenShareBlur: true, nsfwBlurred: false, maskedSecret: false, secretShown: false
        )))
    }

    @Test("each conversion outcome closes the window or says why it did not")
    func whenConversionEnds_thenTheResultIsSaidPlainly() {
        #expect(TextEditPolicy.snippetResult(for: .converted) == .saved)
        #expect(!TextEditPolicy.snippetResult(for: .needsPlaceholder).closesEditor)
        #expect(!TextEditPolicy.snippetResult(for: .notConvertible).closesEditor)
        #expect(!TextEditPolicy.snippetResult(for: .missing).closesEditor)
    }

    @Test("leaving the text saves only a real, non-blank change, and a blank text puts the stored one back")
    func whenLeavingTheText_thenOnlyARealChangeIsSaved() {
        #expect(TextEditPolicy.onLeave(original: "a", draft: "a") == .nothing)
        #expect(TextEditPolicy.onLeave(original: "a", draft: "b") == .save)
        #expect(TextEditPolicy.onLeave(original: "a", draft: " \n ") == .restore)
        #expect(TextEditPolicy.onLeave(original: "a", draft: "") == .restore)
    }

    @Test("a draft is written only over the text it started from; a clip changed meanwhile keeps that change")
    func whenTheClipChangedMeanwhile_thenTheDraftIsNotWritten() {
        #expect(TextEditPolicy.mayWrite(startedAt: "hash-1", current: "hash-1"))
        #expect(!TextEditPolicy.mayWrite(startedAt: "hash-1", current: "hash-2"))
        #expect(!TextEditPolicy.mayWrite(startedAt: "hash-1", current: nil))
        #expect(!TextEditPolicy.staleResult.closesEditor)
    }

    @Test("a revised write says in words whether it was saved, overtaken by another change, or the clip is gone")
    func whenARevisedWriteComesBack_thenEachAnswerHasItsOwnWords() {
        #expect(TextEditPolicy.result(for: RevisedTextEdit.written(.saved, revision: "h2")) == .saved)
        #expect(TextEditPolicy.result(for: RevisedTextEdit.stale) == TextEditPolicy.staleResult)
        #expect(TextEditPolicy.result(for: RevisedTextEdit.gone) == TextEditPolicy.goneResult)
        #expect(TextEditPolicy.goneResult != TextEditPolicy.staleResult)
    }

    @Test("a revised Make Question says what happened in the words a text save uses, with the next revision")
    func whenRevisedConversionEnds_thenTheWindowGetsAResultAndRevision() {
        #expect(TextEditPolicy.commit(for: .converted(revision: "r2")) == TextEditPolicy.Commit(
            result: .saved, revision: "r2"
        ))
        #expect(TextEditPolicy.commit(for: .stale).result == TextEditPolicy.staleResult)
        #expect(TextEditPolicy.commit(for: .gone).result == TextEditPolicy.goneResult)
        #expect(TextEditPolicy.commit(for: .refused(.notConvertible)).result
            == TextEditPolicy.snippetResult(for: .notConvertible))
        #expect(TextEditPolicy.commit(for: .stale).revision == nil)
    }

    @Test("policyRefusal maps known size/media errors and returns nil for unexpected errors")
    func whenMappingSaveErrors_thenPolicyErrorsSurfaceAndOthersFallback() {
        struct Unexpected: Error {}
        let tooLarge = ClipSizePolicy.TooLarge(message: "Too large to keep.")
        #expect(TextEditPolicy.policyRefusal(for: tooLarge) == tooLarge.message)
        #expect(TextEditPolicy.refusal(for: tooLarge) == tooLarge.message)

        let mediaErr = MediaAdmissionError.explicitLink
        #expect(TextEditPolicy.policyRefusal(for: mediaErr) == mediaErr.localizedDescription)
        #expect(TextEditPolicy.refusal(for: mediaErr) == mediaErr.localizedDescription)

        #expect(TextEditPolicy.policyRefusal(for: Unexpected()) == nil)
        #expect(TextEditPolicy.refusal(for: Unexpected()) == TextEditPolicy.failedMessage)
        #expect(TextEditPolicy.refusal(for: Unexpected(), fallback: "Custom") == "Custom")
    }
}
