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
}
