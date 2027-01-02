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

    @Test("clips keep the order they were picked in, wherever they stand on the shelf")
    func whenPickedOutOfShelfOrder_thenPickOrderStays() {
        var selection = GridSelection()
        selection.toggle(c)
        selection.toggle(a)
        selection.toggle(b)

        #expect(selection.inPickOrder == [c, a, b])
    }

    @Test("a clip that is taken out and picked again goes last")
    func whenPickedAgain_thenLast() {
        var selection = GridSelection()
        selection.toggle(a)
        selection.toggle(b)
        selection.toggle(c)

        selection.toggle(a)
        #expect(selection.inPickOrder == [b, c])
        selection.toggle(a)

        #expect(selection.inPickOrder == [b, c, a])
    }

    @Test("select all keeps what was picked first and adds the rest in the shelf's order")
    func whenSelectAllAfterAPick_thenPickThenShelfOrder() {
        var selection = GridSelection()
        selection.toggle(c)

        selection.selectAll([a, b, c])

        #expect(selection.inPickOrder == [c, a, b])
    }

    @Test("prune drops clips that are gone and keeps the ones a search hides")
    func whenPruned_thenOnlyAvailableRemain() {
        var selection = GridSelection()
        selection.selectAll([a, b, c])

        selection.prune { $0 != a }

        #expect(selection.inPickOrder == [b, c])
        #expect(!selection.contains(a))
    }

    @Test("a search that hides picked clips neither moves them nor loses count of them")
    func whenSomeAreHidden_thenOrderStays() {
        var selection = GridSelection()
        selection.toggle(b)
        selection.toggle(c)
        selection.toggle(a)

        #expect(selection.hiddenCount(shown: [c]) == 2)
        #expect(selection.hiddenCount(shown: [a, b, c]) == 0)
        #expect(selection.inPickOrder == [b, c, a])
    }

    @Test("a picked clip has its place in the order as its number, from 1, also while a search hides others")
    func whenPicked_thenNumbered() {
        var selection = GridSelection()
        selection.toggle(c)
        selection.toggle(a)

        #expect(selection.number(of: c) == 1)
        #expect(selection.number(of: a) == 2)
        #expect(selection.number(of: b) == nil)
    }

    @Test("the numbers close up when a clip is taken out, and it gets the last one when it is picked again")
    func whenOneIsTakenOut_thenNumbersCloseUp() {
        var selection = GridSelection([a, b, c])

        selection.toggle(a)
        #expect([a, b, c].map { selection.number(of: $0) } == [nil, 1, 2])
        selection.toggle(a)
        #expect([a, b, c].map { selection.number(of: $0) } == [3, 1, 2])

        selection.prune { $0 != b }
        #expect([a, b, c].map { selection.number(of: $0) } == [2, nil, 1])
    }

    @Test("clear empties the selection")
    func whenCleared_thenEmpty() {
        var selection = GridSelection()
        selection.toggle(a)

        selection.clear()

        #expect(selection.isEmpty)
        #expect(selection.inPickOrder.isEmpty)
        #expect(selection.number(of: a) == nil)
    }
}
