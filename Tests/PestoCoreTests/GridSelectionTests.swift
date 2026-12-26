// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore

@Suite("GridSelection")
struct GridSelectionTests {
    private let a = UUID()
    private let b = UUID()
    private let c = UUID()

    @Test("toggle selects, then deselects")
    func whenToggledTwice_thenEmpty() {
        var selection = GridSelection()

        selection.toggle(a)
        #expect(selection.contains(a))
        selection.toggle(a)

        #expect(selection.isEmpty)
    }

    @Test("select all adds what is shown to what was picked before a search")
    func whenSelectAll_thenShownJoinTheSelection() {
        var selection = GridSelection()
        selection.toggle(c)

        selection.selectAll([a, b])

        #expect(selection.count == 3)
        #expect(selection.hiddenCount(shown: [a, b]) == 1)
    }

    @Test("ordered follows the visible list, not the order of selection")
    func whenSelectedOutOfOrder_thenOrderedByVisibleList() {
        var selection = GridSelection()
        selection.toggle(c)
        selection.toggle(a)

        #expect(selection.ordered(in: [a, b, c]) == [a, c])
    }

    @Test("items that left the list are not returned, so a shifted list cannot select the wrong item")
    func whenListChanges_thenSelectionFollowsItemsNotPositions() {
        var selection = GridSelection()
        selection.toggle(b)

        // A new item lands at index 0: b moves from index 0 to index 1.
        let after = [c, b]

        #expect(selection.ordered(in: after) == [b])
    }

    @Test("prune drops clips that are gone and keeps the ones a search hides")
    func whenPruned_thenOnlyAvailableRemain() {
        var selection = GridSelection()
        selection.selectAll([a, b, c])

        selection.prune { $0 != a }

        #expect(selection.ordered(in: [a, b, c]) == [b, c])
    }

    @Test("hidden clips follow the shown ones, in the order they are given")
    func whenSomeAreHidden_thenShownFirst() {
        var selection = GridSelection()
        selection.selectAll([a, b, c])

        let ids = selection.ordered(shown: [c]) { hidden in
            #expect(Set(hidden) == [self.a, self.b])
            return [self.b, self.a]
        }

        #expect(ids == [c, b, a])
        #expect(selection.hiddenCount(shown: [c]) == 2)
    }

    @Test("nothing is sorted while every picked clip is on the shelf")
    func whenNothingIsHidden_thenNoSort() {
        var selection = GridSelection()
        selection.selectAll([a, b])
        var sorts = 0

        let ids = selection.ordered(shown: [b, a, c]) { hidden in
            sorts += 1
            return hidden
        }

        #expect(ids == [b, a])
        #expect(sorts == 0)
    }

    @Test("clear empties the selection")
    func whenCleared_thenEmpty() {
        var selection = GridSelection()
        selection.toggle(a)

        selection.clear()

        #expect(selection.isEmpty)
    }
}
