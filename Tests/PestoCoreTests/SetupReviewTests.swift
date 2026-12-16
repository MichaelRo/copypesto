// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore

@Suite("Review Your Setup: which rows show, what they say, and what is worth a look")
struct SetupReviewTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func evidence(_ kind: UsageEvidence.Kind, count: Int, days: Int) -> UsageEvidence {
        var evidence = UsageEvidence()
        for index in 0..<count {
            let day = calendar.date(byAdding: .day, value: -(index % days), to: now) ?? now
            evidence.record(kind, at: day, calendar: calendar)
        }
        return evidence
    }

    private func review(
        _ platform: SetupPlatform = .mac,
        facts: SetupFacts = SetupFacts(),
        evidence: UsageEvidence = UsageEvidence()
    )
    -> SetupReview {
        SetupReview(platform: platform, facts: facts, evidence: evidence, now: now, calendar: calendar)
    }

    private func row(_ choice: SetupChoice, in review: SetupReview) -> SetupRow? {
        (review.worthALook + review.sections.flatMap(\.rows)).first { $0.choice == choice }
    }

    @Test("a Mac with everything settled is all set, and lists its rows in Start, Privacy and History")
    func whenNothingNeedsALook_thenAllSet() {
        let review = review(facts: .settled)
        #expect(review.worthALook.isEmpty)
        #expect(review.sections.map(\.section) == [.start, .privacy, .history])
        #expect(review.sections.flatMap(\.rows).map(\.choice) == [
            .openShelf, .launchAtLogin, .updateChecks,
            .historyLock, .linkPreviews, .remoteCopies, .screenSharing,
            .retention, .backup, .sync
        ])
    }

    @Test("a permission row shows only while it needs attention, and then first in Worth a look")
    func whenPermissionMissing_thenItLeadsWorthALook() {
        var facts = SetupFacts.settled
        #expect(row(.accessibility, in: review(facts: facts)) == nil)
        #expect(row(.pasteAccess, in: review(facts: facts)) == nil)

        facts.accessibilityTrusted = false
        facts.pasteAccessNeedsAttention = true
        let review = review(facts: facts, evidence: evidence(.remoteCopySkipped, count: 9, days: 3))
        #expect(review.worthALook.map(\.choice).prefix(2) == [.accessibility, .pasteAccess])
        #expect(review.worthALook.first?.note == .attention(.accessibilityMissing))
    }

    @Test("launch at login and update checks recommend On only when they are off")
    func whenFixedRowsOff_thenRecommendedOn() {
        var facts = SetupFacts.settled
        #expect(row(.launchAtLogin, in: review(facts: facts))?.note == SetupNote.none)
        facts.launchesAtLogin = false
        facts.checksForUpdates = false
        let review = review(facts: facts)
        #expect(row(.launchAtLogin, in: review)?.note == .recommendedOn)
        #expect(row(.updateChecks, in: review)?.note == .recommendedOn)
        #expect(review.worthALook.isEmpty, "a fixed recommendation never claims the top of the sheet")
    }

    @Test("skipped remote copies become evidence at 3 on 2 days, and only while the switch is off")
    func whenRemoteCopiesSkipped_thenEvidenceAtThreshold() {
        var facts = SetupFacts.settled
        facts.keepsRemoteCopies = false
        #expect(row(.remoteCopies, in: review(facts: facts, evidence: evidence(.remoteCopySkipped, count: 3, days: 1)))?
            .note == SetupNote.none)

        let shown = review(facts: facts, evidence: evidence(.remoteCopySkipped, count: 5, days: 2))
        #expect(shown.worthALook.map(\.choice) == [.remoteCopies])
        #expect(shown.worthALook.first?.note == .evidence(.remoteCopiesSkipped(5)))
        #expect(
            !shown.sections.flatMap(\.rows).contains { $0.choice == .remoteCopies },
            "a row in Worth a look is not repeated below"
        )

        facts.keepsRemoteCopies = true
        #expect(row(.remoteCopies, in: review(facts: facts, evidence: evidence(.remoteCopySkipped, count: 5, days: 2)))?
            .note == SetupNote.none)
    }

    @Test("links copied with previews off become evidence at 5 on 3 days")
    func whenLinksCopied_thenLinkPreviewEvidence() {
        var facts = SetupFacts.settled
        facts.linkPreviews = false
        facts.linksCopied = SetupFacts.Count(total: 12, days: 3)
        #expect(review(facts: facts).worthALook.first?.note == .evidence(.linksCopied(12)))
        facts.linksCopied = SetupFacts.Count(total: 12, days: 2)
        #expect(review(facts: facts).worthALook.isEmpty)
    }

    @Test("the shelf row speaks only for someone who opens it from the menu bar and never with the shortcut")
    func whenShelfOpenedFromMenuBarOnly_thenShortcutEvidence() {
        var evidence = evidence(.shelfOpenedFromMenuBar, count: 9, days: 3)
        #expect(review(facts: .settled, evidence: evidence).worthALook.first?.note == .evidence(.shelfFromMenuBar(9)))
        evidence.record(.shelfOpenedByShortcut, at: now, calendar: calendar)
        #expect(review(facts: .settled, evidence: evidence).worthALook.isEmpty)
    }

    @Test("a backup never set up speaks at 10 pinned clips and snippets; a backup problem is attention")
    func whenBackupUnprotected_thenEvidenceOrAttention() {
        var facts = SetupFacts.settled
        facts.backupIsSetUp = false
        facts.pinnedAndSnippets = 9
        #expect(review(facts: facts).worthALook.isEmpty)
        facts.pinnedAndSnippets = 18
        #expect(review(facts: facts).worthALook.first?.note == .evidence(.unprotectedClips(18)))

        facts = .settled
        facts.backupProblem = true
        #expect(review(facts: facts).worthALook.first?.note == .attention(.backupProblem))
    }

    @Test("Worth a look holds three at most: attention first, then evidence by count")
    func whenManyQualify_thenCappedAndOrdered() {
        var facts = SetupFacts.settled
        facts.accessibilityTrusted = false
        facts.linkPreviews = false
        facts.linksCopied = SetupFacts.Count(total: 7, days: 3)
        facts.keepsRemoteCopies = false
        facts.backupIsSetUp = false
        facts.pinnedAndSnippets = 40
        let review = review(facts: facts, evidence: evidence(.remoteCopySkipped, count: 20, days: 4))
        #expect(review.worthALook.map(\.choice) == [.accessibility, .backup, .remoteCopies])
        #expect(
            row(.linkPreviews, in: review)?.note == .evidence(.linksCopied(7)),
            "a row past the cap keeps its evidence line in its own section"
        )
    }

    @Test("attention outranks any evidence, even when its row comes last on the sheet")
    func whenAttentionIsLastInLayout_thenItStillLeads() {
        var facts = SetupFacts.settled
        facts.backupProblem = true
        facts.keepsRemoteCopies = false
        facts.linkPreviews = false
        facts.linksCopied = SetupFacts.Count(total: 30, days: 5)
        let review = review(facts: facts, evidence: evidence(.remoteCopySkipped, count: 20, days: 4))
        #expect(review.worthALook.map(\.choice) == [.backup, .linkPreviews, .remoteCopies])
    }

    @Test("a row already seen keeps its evidence below but never returns to the top")
    func whenSeen_thenStaysInItsSection() {
        var facts = SetupFacts.settled
        facts.keepsRemoteCopies = false
        var evidence = evidence(.remoteCopySkipped, count: 5, days: 2)
        evidence.markSeen(SetupChoice.remoteCopies.rawValue)
        let review = review(facts: facts, evidence: evidence)
        #expect(review.worthALook.isEmpty)
        #expect(row(.remoteCopies, in: review)?.note == .evidence(.remoteCopiesSkipped(5)))
    }

    @Test("while the history is locked or covered, only attention rows show and no row carries evidence")
    func whenLockedOrCovered_thenNoEvidence() {
        var facts = SetupFacts.settled
        facts.keepsRemoteCopies = false
        facts.accessibilityTrusted = false
        facts.contentIsHidden = true
        let review = review(facts: facts, evidence: evidence(.remoteCopySkipped, count: 9, days: 3))
        #expect(review.worthALook.map(\.choice) == [.accessibility])
        #expect(row(.remoteCopies, in: review)?.note == SetupNote.none)
    }

    @Test("rows that closed the sheet unchanged in Worth a look are the ones to mark seen")
    func whenClosed_thenOnlyUnresolvedTopRowsAreSeen() {
        var facts = SetupFacts.settled
        facts.keepsRemoteCopies = false
        facts.accessibilityTrusted = false
        let review = review(facts: facts, evidence: evidence(.remoteCopySkipped, count: 5, days: 2))
        #expect(review.choicesToMarkSeen(resolved: []) == [.remoteCopies], "attention rows are never marked seen")
        #expect(review.choicesToMarkSeen(resolved: [.remoteCopies]).isEmpty)
    }

    @Test("setup and the welcome show a fixed subset, with no notes at all")
    func whenSetupSubset_thenFixedRows() {
        #expect(SetupReview.setupChoices(for: .mac) == [.remoteCopies, .linkPreviews, .retention, .updateChecks])
        #expect(SetupReview.setupChoices(for: .iPhone) == [.linkPreviews, .historyLock])
        #expect(SetupReview.setupChoices(for: .iPad) == [.linkPreviews, .historyLock])
    }

    @Test("an iPhone lists Capture, Privacy, Other devices and History, with no Mac-only rows")
    func whenIPhone_thenItsOwnRows() {
        var facts = SetupFacts.settled
        facts.keyboardIsSetUp = true
        let review = review(.iPhone, facts: facts)
        #expect(review.sections.map(\.section) == [.capture, .privacy, .otherDevices, .history])
        let choices = review.sections.flatMap(\.rows).map(\.choice)
        #expect(choices == [
            .addCopiesOnOpen, .keyboardAndAutoFill, .keyboardSavesAutomatically,
            .historyLock, .linkPreviews, .sync, .remoteCopies, .retention, .backup
        ])
        facts.keyboardIsSetUp = false
        #expect(!self.review(.iPhone, facts: facts).sections.flatMap(\.rows).contains {
            $0.choice == .keyboardSavesAutomatically
        })
    }

    @Test("on an iPhone, copies added by hand speak for Add copies on open; a refusal from iOS is attention")
    func whenAddedByHand_thenAddOnOpenEvidence() {
        var facts = SetupFacts.settled
        facts.addsCopiesOnOpen = false
        let shown = review(.iPhone, facts: facts, evidence: evidence(.copyAddedByHand, count: 9, days: 3))
        #expect(shown.worthALook.first?.note == .evidence(.addedByHand(9)))

        facts.addsCopiesOnOpen = true
        facts.addCopiesBlocked = true
        #expect(review(.iPhone, facts: facts).worthALook.first?.note == .attention(.addCopiesBlocked))
    }
}
