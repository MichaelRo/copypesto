// SPDX-License-Identifier: MIT
import Foundation
import Observation
import PestoCore
import Testing
@testable import Pesto

private final class ChangeCounter: @unchecked Sendable {
    var changes = 0
}

@MainActor
private final class ButtonState {
    var isDown: Bool

    init(_ isDown: Bool) {
        self.isDown = isDown
    }
}

extension HostedGlobals {
    @Suite("App state only notifies a view about what it reads, and only on a change")
    @MainActor
    struct AppStatePublishingTests {
        /// Reads `read` once, the way a view's body does, and counts the first change to anything it read.
        private func watch(_ read: @MainActor () -> Void) -> ChangeCounter {
            let counter = ChangeCounter()
            withObservationTracking(read) { counter.changes += 1 }
            return counter
        }

        @Test("rechecking Accessibility with nothing changed notifies nothing")
        func whenAccessibilityIsUnchanged_thenNothingIsNotified() async {
            let state = AppState()
            let counter = watch { _ = state.hasAccessibilityPermission }

            state.recheckAccessibility()
            state.recheckAccessibility()
            await Task.yield()

            #expect(counter.changes == 0)
        }

        @Test("a view that reads the search text is not redrawn by a drag starting")
        func whenAnotherPropertyChanges_thenAReaderOfSearchTextIsNotNotified() async {
            let state = AppState()
            let counter = watch { _ = state.searchText }

            state.isDragging = true
            state.isOverlayVisible = true
            state.isCapturingPaused = true
            await Task.yield()
            #expect(counter.changes == 0)

            state.searchText = "pesto"
            await Task.yield()
            #expect(counter.changes == 1)
        }

        @Test("setting the shelf hidden calls the paste hook, and showing it does not")
        func whenTheShelfIsHidden_thenTheHookRuns() {
            let state = AppState()
            var hidden = 0
            state.onOverlayHidden = { hidden += 1 }

            state.isOverlayVisible = true
            #expect(hidden == 0)
            state.isOverlayVisible = false
            #expect(hidden == 1)
        }

        @Test("an AI result and the loading state reach their hooks")
        func whenAIChanges_thenTheHooksRun() {
            let state = AppState()
            var loading = 0
            state.onAILoading = { loading += 1 }

            state.aiIsLoading = true
            state.aiIsLoading = false

            #expect(loading == 1)
        }

        private func waitUntil(
            timeout: Duration = .seconds(1),
            condition: @MainActor () -> Bool
        ) async
        -> Bool {
            let deadline = ContinuousClock.now + timeout
            while !condition() {
                if ContinuousClock.now >= deadline { return false }
                try? await Task.sleep(for: .milliseconds(5))
            }
            return true
        }

        @Test("a cancelled collection-chip drag clears draggingPinboardID and isDragging after mouse-up")
        func whenCollectionChipDragCancels_thenDragStateClears() async {
            let state = AppState()
            let chipID = UUID()
            let button = ButtonState(true)
            var polls = 0
            var restored = 0
            state.onDragEnded = { restored += 1 }

            state.beginPinboardDrag(
                chipID,
                isButtonDown: {
                    polls += 1
                    return button.isDown
                },
                pollInterval: .milliseconds(5),
                settleDelay: .milliseconds(10)
            )
            #expect(await waitUntil { polls >= 2 })
            #expect(state.draggingPinboardID == chipID)
            #expect(state.isDragging)
            #expect(restored == 0)

            button.isDown = false
            #expect(await waitUntil { state.draggingPinboardID == nil && !state.isDragging })
            #expect(await waitUntil { restored == 1 }, "a drag takes the keyboard from the shelf")
        }

        @Test("a collection chip dropped in a new place gives the shelf its keyboard back too")
        func whenCollectionChipIsDropped_thenKeyFocusIsRestored() async {
            let state = AppState()
            let button = ButtonState(true)
            var restored = 0
            state.onDragEnded = { restored += 1 }
            state.beginPinboardDrag(
                UUID(), isButtonDown: { button.isDown }, pollInterval: .milliseconds(5), settleDelay: .milliseconds(10)
            )

            state.clearDragState()
            button.isDown = false

            #expect(await waitUntil { restored == 1 })
            #expect(!state.isDragging)
        }

        @Test("starting a second collection-chip drag prevents the first watchdog from clearing it")
        func whenSecondCollectionChipDragStarts_thenFirstWatchdogDoesNotClearIt() async {
            let state = AppState()
            let firstID = UUID()
            let secondID = UUID()
            let firstButton = ButtonState(false)
            let secondButton = ButtonState(true)
            var firstPolled = false
            var secondPolls = 0

            state.beginPinboardDrag(
                firstID,
                isButtonDown: {
                    firstPolled = true
                    return firstButton.isDown
                },
                pollInterval: .milliseconds(5),
                settleDelay: .milliseconds(250)
            )
            #expect(await waitUntil { firstPolled })
            // First watchdog is now inside its 250 ms settleDelay; starting the second drag must cancel it.
            #expect(state.draggingPinboardID == firstID)
            state.beginPinboardDrag(
                secondID,
                isButtonDown: {
                    secondPolls += 1
                    return secondButton.isDown
                },
                pollInterval: .milliseconds(5),
                settleDelay: .milliseconds(10)
            )
            #expect(await waitUntil { secondPolls >= 4 })
            try? await Task.sleep(for: .milliseconds(60))
            #expect(state.draggingPinboardID == secondID)
            #expect(state.isDragging)

            secondButton.isDown = false
            #expect(await waitUntil { state.draggingPinboardID == nil && !state.isDragging })
        }

        @Test("collection-chip drag clears stale clip drag state and closing the shelf clears drag state")
        func whenChipDragReplacesClipDragAndShelfCloses_thenStateStaysConsistent() {
            let state = AppState()
            state.isOverlayVisible = true
            state.draggingItemID = UUID()
            state.isDragging = true

            let chipID = UUID()
            state.beginPinboardDrag(chipID, isButtonDown: { true })
            #expect(state.draggingItemID == nil)
            #expect(state.draggingPinboardID == chipID)
            #expect(state.isDragging)

            state.close()
            #expect(state.draggingPinboardID == nil)
            #expect(state.draggingItemID == nil)
            #expect(!state.isDragging)
        }

        @Test("dropping a collection chip in a gap computes reorder even when liveOrder was not set")
        func whenChipDropsInGapWithoutLiveOrder_thenResolvedOrderReorders() {
            let a = UUID(), b = UUID(), c = UUID()
            let base = [a, b, c]
            let slots: [UUID: CGRect] = [
                a: CGRect(x: 0, y: 0, width: 80, height: 28),
                b: CGRect(x: 88, y: 0, width: 80, height: 28),
                c: CGRect(x: 176, y: 0, width: 80, height: 28)
            ]

            let viaBar = ChipRowDropDelegate.fallbackOrder(
                source: a,
                baseOrder: base,
                insertionBar: CollectionReorder.InsertionBar(target: c, side: .after),
                slots: slots,
                pointerX: 250
            )
            #expect(viaBar == [b, c, a])

            let viaPointer = ChipRowDropDelegate.fallbackOrder(
                source: a,
                baseOrder: base,
                insertionBar: nil,
                slots: slots,
                pointerX: 250
            )
            #expect(viaPointer == [b, c, a])
        }

        @Test("ending a chip drag in the floating window restores floating window focus")
        func whenChipDragEndsInPinnedWindow_thenPinnedFocusHandlerFires() async {
            let state = AppState()
            state.isPinnedWindowVisible = true
            state.isOverlayVisible = false
            var pinnedRestored = 0
            var shelfRestored = 0
            state.onPinnedDragEnded = { pinnedRestored += 1 }
            state.onDragEnded = { shelfRestored += 1 }

            state.pinboardDragEnded()

            #expect(await waitUntil { pinnedRestored == 1 })
            #expect(shelfRestored == 0)
        }
    }
}
