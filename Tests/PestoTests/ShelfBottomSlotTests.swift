// SPDX-License-Identifier: MIT
import AppKit
import Testing
@testable import Pesto

@Suite("What the band under the cards shows")
struct ShelfBottomSlotTests {
    private let everything = ShelfBottomSlot.Inputs(
        offersUndo: true, hasSuggestion: true, hasAnnouncement: true, showsClickHint: true
    )

    @Test("a selection leaves room for its bar: only Undo stays")
    func whenClipsAreSelected_thenNoticesWait() {
        var inputs = everything
        inputs.isSelectionBarVisible = true
        #expect(ShelfBottomSlot.choose(inputs) == .undo)

        inputs.offersUndo = false
        #expect(ShelfBottomSlot.choose(inputs) == nil)
    }

    @Test("without a selection the order is Undo, a suggestion, a notice, the hint")
    func whenNothingIsSelected_thenTheOrderHolds() {
        var inputs = everything
        #expect(ShelfBottomSlot.choose(inputs) == .undo)
        inputs.offersUndo = false
        #expect(ShelfBottomSlot.choose(inputs) == .suggestion)
        inputs.isLocked = true
        #expect(ShelfBottomSlot.choose(inputs) == .announcement)
        inputs.isCovered = true
        #expect(ShelfBottomSlot.choose(inputs) == .clickHint)
        #expect(ShelfBottomSlot.choose(.init()) == nil)
    }

    @Test("a shelf covered for a share says so, ahead of everything but Undo, a selection and the lock")
    func whenCoveredByAShare_thenTheWayBackShows() {
        var inputs = everything
        inputs.isCovered = true
        inputs.isCoveredByShare = true
        #expect(ShelfBottomSlot.choose(inputs) == .undo)
        inputs.offersUndo = false
        inputs.offersImport = true
        #expect(ShelfBottomSlot.choose(inputs) == .shareCover)
        inputs.isSelectionBarVisible = true
        #expect(ShelfBottomSlot.choose(inputs) == nil)
        inputs.isSelectionBarVisible = false
        inputs.isLocked = true
        #expect(ShelfBottomSlot.choose(inputs) == .clickHint)
    }
}
