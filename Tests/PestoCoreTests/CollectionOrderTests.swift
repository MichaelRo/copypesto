// SPDX-License-Identifier: MIT
import Foundation
import SwiftData
import Testing
@testable import PestoCore

@Suite("Order of clips in a collection")
struct CollectionOrderTests {
    private let container: ModelContainer
    private let context: ModelContext

    init() throws {
        container = try ModelContainerSetup.makeInMemory()
        context = ModelContext(container)
    }

    private func clip(_ name: String, at seconds: Double, order: Int? = nil) -> ClipboardItem {
        let item = ClipboardItem(
            type: .text, previewText: name, contentHash: name, byteSize: name.utf8.count, deviceID: "t",
            sequenceNumber: Int64(seconds)
        )
        item.timestamp = Date(timeIntervalSince1970: seconds)
        context.insert(item)
        if let order { item.collectionOrder = order }
        return item
    }

    @Test("clips the person placed come first, in the order they were placed")
    func whenOrdered_thenByPosition() {
        let third = clip("c", at: 100, order: 2)
        let first = clip("a", at: 1, order: 0)
        let second = clip("b", at: 50, order: 1)
        #expect(CollectionOrder.sorted([third, first, second]).map(\.previewText) == ["a", "b", "c"])
    }

    @Test("clips never placed come first (newest first), followed by placed ones in hand order")
    func whenUnordered_thenBeforeOrderedNewestFirst() {
        let old = clip("old", at: 1)
        let placed = clip("placed", at: 2, order: 5)
        let new = clip("new", at: 9)
        #expect(CollectionOrder.sorted([old, new, placed]).map(\.previewText) == ["new", "old", "placed"])
    }

    @Test("a placed clip at Int.min still sorts after unplaced clips")
    func whenPlacedAtIntMin_thenUnplacedStillComesFirst() {
        let placedMin = clip("placed-min", at: 100, order: Int.min)
        let unplaced = clip("unplaced", at: 1)
        #expect(CollectionOrder.sorted([placedMin, unplaced]).map(\.previewText) == ["unplaced", "placed-min"])
    }

    @Test("dragging inside a mixed unplaced-and-placed collection preserves visible order")
    func whenReorderingMixedUnplacedAndPlaced_thenResultMatchesDropOrder() {
        let oldPlaced = clip("old-placed", at: 1, order: 0)
        let legacyNew = clip("legacy-new", at: 10)
        let brandNew = clip("brand-new", at: 20)
        let updates = CollectionOrder.reorderUpdates(
            in: [oldPlaced, legacyNew, brandNew],
            moving: oldPlaced.id,
            relativeTo: brandNew.id,
            side: .after
        )
        for item in [oldPlaced, legacyNew, brandNew] {
            if let order = updates[item.id] { item.collectionOrder = order }
        }
        #expect(
            CollectionOrder.sorted([oldPlaced, legacyNew, brandNew]).map(\.previewText)
                == ["brand-new", "old-placed", "legacy-new"]
        )
    }

    @Test("two clips with the same position fall back to newest first")
    func whenSamePosition_thenNewestFirst() {
        let older = clip("older", at: 1, order: 3)
        let newer = clip("newer", at: 2, order: 3)
        #expect(CollectionOrder.sorted([older, newer]).map(\.previewText) == ["newer", "older"])
    }

    @Test("an empty list stays empty")
    func whenEmpty_thenEmpty() {
        #expect(CollectionOrder.sorted([]).isEmpty)
    }

    @Test("clips that tie on everything keep one order, whatever order they arrive in")
    func whenTied_thenSameOrderForAnyInput() {
        let clips = (0..<6).map { clip("tie\($0)", at: 5) }
        let forward = CollectionOrder.sorted(clips).map(\.id)
        let backward = CollectionOrder.sorted(clips.reversed()).map(\.id)
        #expect(forward == backward)
    }
}
