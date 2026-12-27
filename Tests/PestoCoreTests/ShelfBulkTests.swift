// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore

@Suite("What a menu action on a selection acts on")
struct ShelfBulkTests {
    @Test("a card in a selection of several acts for the whole selection")
    func whenCardIsInSelection_thenAllAreTargets() {
        let a = UUID(), b = UUID(), c = UUID()
        #expect(ShelfBulk.targets(selection: [a, b], requestedFor: b) == [a, b])
        #expect(ShelfBulk.targets(selection: [a, b], requestedFor: c) == [c])
        #expect(ShelfBulk.targets(selection: [a], requestedFor: a) == [a])
        #expect(ShelfBulk.targets(selection: [], requestedFor: c) == [c])
    }

    @Test("Pin pins all unless every clip is pinned")
    func whenPinning_thenAllOrNone() {
        #expect(ShelfBulk.shouldPin(isPinned: [true, false]))
        #expect(ShelfBulk.shouldPin(isPinned: [false, false]))
        #expect(ShelfBulk.shouldPin(isPinned: []))
        #expect(!ShelfBulk.shouldPin(isPinned: [true, true]))
    }

    private func candidate(
        _ type: ClipboardType = .image, nsfw: Bool = false, secret: Bool = false, covered: Bool = false,
        concealed: Bool = false
    )
    -> ShelfBulk.SensitivityCandidate {
        .init(
            id: UUID(), type: type, isNSFW: nsfw, isHiddenSecret: secret, isCovered: covered, isConcealed: concealed
        )
    }

    @Test("Mark as Sensitive marks every eligible clip and skips hidden secrets and covered clips")
    func whenMixed_thenSecretsAndCoveredAreSkipped() {
        let plain = candidate(), already = candidate(nsfw: true), secret = candidate(.text, secret: true)
        let covered = candidate(covered: true)

        let plan = ShelfBulk.sensitivityPlan([plain, already, secret, covered], platform: .mac)

        #expect(plan.targets == [plain.id, already.id])
        #expect(plan.makeSensitive)
        #expect(plan.skipped == 2)
    }

    @Test("when every eligible clip is already sensitive, the action marks them not sensitive")
    func whenAllSensitive_thenMarkNotSensitive() {
        let plan = ShelfBulk.sensitivityPlan([candidate(nsfw: true), candidate(nsfw: true)], platform: .iOS)

        #expect(!plan.makeSensitive)
        #expect(plan.skipped == 0)
    }

    @Test("a selection of clips that cannot be marked has nothing to act on")
    func whenNoneEligible_thenNoTargets() {
        let plan = ShelfBulk.sensitivityPlan([candidate(.text, secret: true)], platform: .mac)

        #expect(plan.targets.isEmpty)
        #expect(plan.skipped == 1)
    }

    @Test("Treat as Secret targets unmasked non-pending clips and skips already-secret and pending clips")
    func whenMixedTreatAsSecret_thenOnlyEligiblePlainClipsAreTargeted() {
        let plain = ShelfBulk.SecretCandidate(id: UUID(), type: .text, sensitivityRaw: nil, analysisPending: false)
        let alreadySecret = ShelfBulk.SecretCandidate(
            id: UUID(), type: .text, sensitivityRaw: "apiKey", analysisPending: false
        )
        let pending = ShelfBulk.SecretCandidate(id: UUID(), type: .text, sensitivityRaw: nil, analysisPending: true)
        let image = ShelfBulk.SecretCandidate(id: UUID(), type: .image, sensitivityRaw: nil, analysisPending: false)

        let targets = ShelfBulk.treatAsSecretTargets([plain, alreadySecret, pending, image])
        #expect(targets == [plain.id, image.id])
    }

    private func revealCandidate(
        secret: Bool = false,
        sensitive: Bool = false,
        covered: Bool = false,
        coverShown: Bool = false,
        secretShown: Bool = false,
        sensitiveShown: Bool = false,
        canAuth: Bool = true
    )
    -> ShelfBulk.RevealCandidate {
        .init(
            id: UUID(),
            isSecret: secret,
            isSensitive: sensitive,
            isCoveredByPrivacy: covered,
            isCoverShown: coverShown,
            isSecretShown: secretShown,
            isSensitiveShown: sensitiveShown,
            canAuthenticate: canAuth
        )
    }

    @Test("multi-select Show ignores regular clips and authenticates once for mixed secrets and sensitive clips")
    func whenMixedRegularSecretSensitive_thenShowsHiddenAndAuthenticatesOnce() {
        let regular = revealCandidate()
        let secret = revealCandidate(secret: true)
        let sensitive = revealCandidate(sensitive: true)

        let plan = ShelfBulk.revealPlan([regular, secret, sensitive])

        #expect(!plan.isEmpty)
        #expect(plan.willShow)
        #expect(plan.needsAuthentication)
        #expect(plan.secretTargets == [secret.id])
        #expect(plan.sensitiveTargets == [sensitive.id])
        #expect(plan.coverTargets.isEmpty)
    }

    @Test("when a secret is shown and a sensitive clip is hidden, Show reveals the hidden one without re-auth")
    func whenSecretShownAndSensitiveHidden_thenShowsSensitiveWithoutAuth() {
        let shownSecret = revealCandidate(secret: true, secretShown: true)
        let hiddenSensitive = revealCandidate(sensitive: true, sensitiveShown: false)

        let plan = ShelfBulk.revealPlan([shownSecret, hiddenSensitive])

        #expect(plan.willShow)
        #expect(!plan.needsAuthentication)
        #expect(plan.secretTargets.isEmpty)
        #expect(plan.sensitiveTargets == [hiddenSensitive.id])
    }

    @Test("when every secret and sensitive clip in a mixed selection is already shown, Hide hides them all")
    func whenAllRevealableShown_thenOffersHide() {
        let regular = revealCandidate()
        let shownSecret = revealCandidate(secret: true, secretShown: true)
        let shownSensitive = revealCandidate(sensitive: true, sensitiveShown: true)

        let plan = ShelfBulk.revealPlan([regular, shownSecret, shownSensitive])

        #expect(!plan.isEmpty)
        #expect(!plan.willShow)
        #expect(!plan.needsAuthentication)
        #expect(plan.secretTargets == [shownSecret.id])
        #expect(plan.sensitiveTargets == [shownSensitive.id])
    }

    @Test("under screen-share cover, first Show lifts only the privacy cover without unmasking secrets (ADR 0003)")
    func whenCoveredByPrivacy_thenFirstShowLiftsCoverOnly() {
        let coveredRegular = revealCandidate(covered: true)
        let coveredSecret = revealCandidate(secret: true, covered: true)

        let firstPass = ShelfBulk.revealPlan([coveredRegular, coveredSecret])
        #expect(firstPass.willShow)
        #expect(!firstPass.needsAuthentication)
        #expect(firstPass.coverTargets == [coveredRegular.id, coveredSecret.id])
        #expect(firstPass.secretTargets.isEmpty)

        let uncoveredRegular = revealCandidate(covered: true, coverShown: true)
        let uncoveredSecret = revealCandidate(secret: true, covered: true, coverShown: true)
        let secondPass = ShelfBulk.revealPlan([uncoveredRegular, uncoveredSecret])
        #expect(secondPass.willShow)
        #expect(secondPass.needsAuthentication)
        #expect(secondPass.secretTargets == [uncoveredSecret.id])
    }

    @Test("when authentication is unavailable, hidden secrets are skipped while sensitive clips can still be shown")
    func whenAuthUnavailable_thenSecretsSkippedAndSensitiveStillOffered() {
        let secret = revealCandidate(secret: true, canAuth: false)
        let sensitive = revealCandidate(sensitive: true, canAuth: false)

        let plan = ShelfBulk.revealPlan([secret, sensitive])

        #expect(plan.willShow)
        #expect(!plan.needsAuthentication)
        #expect(plan.secretTargets.isEmpty)
        #expect(plan.sensitiveTargets == [sensitive.id])
    }

    @Test("a selection of only regular uncovered clips produces an empty reveal plan")
    func whenOnlyRegularClips_thenRevealPlanIsEmpty() {
        let plan = ShelfBulk.revealPlan([revealCandidate(), revealCandidate()])
        #expect(plan.isEmpty)
    }

    @Test("pending clips are never shown under privacy cover or as secrets/sensitive until analysis finishes")
    func whenPendingClipsInSelection_thenExcludedFromShow() {
        let pendingCovered = ShelfBulk.RevealCandidate(
            id: UUID(), isSecret: false, isSensitive: true, isCoveredByPrivacy: true,
            isCoverShown: false, isSecretShown: false, isSensitiveShown: false,
            canAuthenticate: true, isPending: true
        )
        let pendingSecret = ShelfBulk.RevealCandidate(
            id: UUID(), isSecret: true, isSensitive: false, isCoveredByPrivacy: false,
            isCoverShown: false, isSecretShown: false, isSensitiveShown: false,
            canAuthenticate: true, isPending: true
        )
        #expect(ShelfBulk.revealPlan([pendingCovered, pendingSecret]).isEmpty)
    }

    @Test("partial cover lifts remaining cover first, and 3rd pass hides both cover and shown secrets")
    func whenPartialCoverAndThirdPass_thenLiftsCoverFirstThenHidesAll() {
        let coveredA = revealCandidate(covered: true, coverShown: false)
        let uncoveredSecret = revealCandidate(secret: true, covered: true, coverShown: true, secretShown: false)
        let partial = ShelfBulk.revealPlan([coveredA, uncoveredSecret])
        #expect(partial.willShow && !partial.needsAuthentication)
        #expect(partial.coverTargets == [coveredA.id])
        #expect(partial.secretTargets.isEmpty)

        let shownCover = revealCandidate(covered: true, coverShown: true)
        let shownSecret = revealCandidate(secret: true, covered: true, coverShown: true, secretShown: true)
        let hidePass = ShelfBulk.revealPlan([shownCover, shownSecret])
        #expect(!hidePass.willShow && !hidePass.needsAuthentication)
        #expect(hidePass.secretTargets == [shownSecret.id])
        #expect(hidePass.coverTargets == [shownCover.id, shownSecret.id])
    }

    @Test("when auth is unavailable, only hidden secrets yield empty plan while already-shown secrets still offer Hide")
    func whenAuthUnavailableWithSecretsOnly_thenHiddenEmptyAndShownHides() {
        let hiddenOnly = ShelfBulk.revealPlan([revealCandidate(secret: true, canAuth: false)])
        #expect(hiddenOnly.isEmpty)

        let shownSecret = revealCandidate(secret: true, secretShown: true, canAuth: false)
        let hidePlan = ShelfBulk.revealPlan([shownSecret])
        #expect(!hidePlan.isEmpty && !hidePlan.willShow)
        #expect(hidePlan.secretTargets == [shownSecret.id])
    }

    @Test("Hide on a shown card hides every shown clip and shows none, though others are still covered")
    func whenHidingFromAShownCard_thenOnlyHides() {
        let shown = revealCandidate(secret: true, secretShown: true)
        let hidden = revealCandidate(secret: true)
        #expect(ShelfBulk.revealPlan([shown, hidden]).willShow)

        let plan = ShelfBulk.hidePlan([shown, hidden])

        #expect(!plan.willShow && !plan.needsAuthentication)
        #expect(plan.secretTargets == [shown.id])
    }
}
