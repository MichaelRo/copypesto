// SPDX-License-Identifier: MIT
import AppKit
import Testing
@testable import Pesto

@Suite("OverlayWindowController — re-show during hide")
@MainActor
struct OverlayReshowTests {
    private func settle(_ seconds: Double) async {
        try? await Task.sleep(for: .seconds(seconds))
    }

    @Test("showing again while the hide animation runs leaves the overlay visible")
    func whenShownDuringHide_thenStillVisibleAfterHideWouldHaveFinished() async {
        let controller = OverlayWindowController(appState: AppState())
        controller.show()
        await settle(0.4)

        controller.hide()
        await settle(0.05)
        controller.show()
        await settle(0.6)

        #expect(controller.overlayWindow.isVisible)
        controller.hide()
        await settle(0.5)
    }

    @Test("a drag that ends with the shelf open gives the shelf its keyboard back, and a closed shelf asks for nothing")
    func whenDragEnds_thenShelfTakesTheKeyboardAgain() async {
        let state = AppState()
        let controller = OverlayWindowController(appState: state)
        var restored = 0
        state.onRestoreKeyFocus = { restored += 1 }

        state.onClipDragStarted?()
        await settle(0.4)
        #expect(restored == 0)

        state.isOverlayVisible = true
        controller.show()
        state.onClipDragStarted?()
        for _ in 0..<200 where restored == 0 {
            await settle(0.02)
        }
        #expect(restored == 1)

        state.isOverlayVisible = false
        controller.hide()
        await settle(0.5)
    }

    @Test("a hide with a completion still runs the completion when the overlay was re-shown")
    func whenReshownDuringHideWithCompletion_thenCompletionStillRuns() async {
        let controller = OverlayWindowController(appState: AppState())
        controller.show()
        await settle(0.4)
        var completed = false

        controller.hide { completed = true }
        await settle(0.05)
        controller.show()
        await settle(0.6)

        #expect(completed)
        controller.hide()
        await settle(0.5)
    }
}
