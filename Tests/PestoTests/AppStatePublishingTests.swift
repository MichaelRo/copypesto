// SPDX-License-Identifier: MIT
import Foundation
import Observation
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

        @Test("a cancelled collection-chip drag clears draggingPinboardID and isDragging after mouse-up")
        func whenCollectionChipDragCancels_thenDragStateClears() async {
            let state = AppState()
            let chipID = UUID()
            let button = ButtonState(true)

            state.beginPinboardDrag(
                chipID,
                isButtonDown: { button.isDown },
                pollInterval: .milliseconds(10),
                settleDelay: .milliseconds(20)
            )
            try? await Task.sleep(for: .milliseconds(35))
            #expect(state.draggingPinboardID == chipID)
            #expect(state.isDragging)

            button.isDown = false
            try? await Task.sleep(for: .milliseconds(80))
            #expect(state.draggingPinboardID == nil)
            #expect(!state.isDragging)
        }

        @Test("starting a second collection-chip drag prevents the first watchdog from clearing it")
        func whenSecondCollectionChipDragStarts_thenFirstWatchdogDoesNotClearIt() async {
            let state = AppState()
            let firstID = UUID()
            let secondID = UUID()
            let firstButton = ButtonState(false)
            let secondButton = ButtonState(true)

            state.beginPinboardDrag(
                firstID,
                isButtonDown: { firstButton.isDown },
                pollInterval: .milliseconds(10),
                settleDelay: .milliseconds(60)
            )
            try? await Task.sleep(for: .milliseconds(25))
            state.beginPinboardDrag(
                secondID,
                isButtonDown: { secondButton.isDown },
                pollInterval: .milliseconds(10),
                settleDelay: .milliseconds(20)
            )
            try? await Task.sleep(for: .milliseconds(90))
            #expect(state.draggingPinboardID == secondID)
            #expect(state.isDragging)

            firstButton.isDown = false
            secondButton.isDown = false
            try? await Task.sleep(for: .milliseconds(80))
            #expect(state.draggingPinboardID == nil)
            #expect(!state.isDragging)
        }
    }
}
