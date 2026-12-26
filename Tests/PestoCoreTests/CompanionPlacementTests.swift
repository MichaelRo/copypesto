// SPDX-License-Identifier: MIT
import CoreGraphics
import Testing
@testable import PestoCore

@Suite("CompanionPlacement")
struct CompanionPlacementTests {
    private static let panel = CGSize(width: 340, height: 320)
    private static let screen = CGRect(x: 0, y: 0, width: 1512, height: 944)

    private func frame(beside window: CGRect?, screens: [CGRect] = [Self.screen], fallback: Int = 0) -> CGRect {
        CompanionPlacement.frame(
            panel: Self.panel, beside: window, visibleFrames: screens, fallbackScreen: fallback
        )
    }

    @Test("it sits to the right of the window, their tops level, with a gap")
    func whenThereIsRoom_thenRight() {
        let window = CGRect(x: 200, y: 200, width: 715, height: 600)

        let result = frame(beside: window)

        #expect(result.minX == window.maxX + CompanionPlacement.gap)
        #expect(result.maxY == window.maxY)
        #expect(result.size == Self.panel)
    }

    @Test("with the window near the right edge it goes to the left")
    func whenRightIsFull_thenLeft() {
        let window = CGRect(x: 700, y: 200, width: 715, height: 600)

        #expect(frame(beside: window).maxX == window.minX - CompanionPlacement.gap)
    }

    @Test("with no room beside the window it goes below, then above")
    func whenSidesAreFull_thenBelowOrAbove() {
        let wide = CGRect(x: 0, y: 500, width: 1512, height: 444)
        #expect(frame(beside: wide).maxY == wide.minY - CompanionPlacement.gap)

        let low = CGRect(x: 0, y: 0, width: 1512, height: 500)
        #expect(frame(beside: low).minY == low.maxY + CompanionPlacement.gap)
    }

    @Test("wherever the window is, the panel stays whole on the window's own display", arguments: [
        CGRect(x: -300, y: 100, width: 715, height: 600),
        CGRect(x: 1200, y: -200, width: 715, height: 600),
        CGRect(x: 0, y: 0, width: 1512, height: 944),
        CGRect(x: 400, y: 700, width: 715, height: 600)
    ])
    func whenTheWindowHangsOffTheScreen_thenThePanelDoesNot(window: CGRect) {
        #expect(Self.screen.contains(frame(beside: window)))
    }

    @Test("with no room anywhere it covers the sidebar before the switches")
    func whenThereIsNoRoom_thenTheSwitchesStayClear() {
        let small = CGRect(x: 0, y: 0, width: 1024, height: 665)
        let window = CGRect(x: 100, y: 20, width: 715, height: 640)

        let result = frame(beside: window, screens: [small])

        #expect(result.minX == small.minX)
        #expect(small.contains(result))
    }

    @Test("it uses the display that shows most of the window")
    func whenThereAreTwoDisplays_thenTheWindowsOwn() {
        let second = CGRect(x: 1512, y: 0, width: 1920, height: 1080)
        let window = CGRect(x: 1400, y: 300, width: 715, height: 600)

        #expect(second.contains(frame(beside: window, screens: [Self.screen, second])))
    }

    @Test("with no window it is centred on the display Pesto is using")
    func whenThereIsNoWindow_thenCentred() {
        let second = CGRect(x: 1512, y: 0, width: 1920, height: 1080)

        let result = frame(beside: nil, screens: [Self.screen, second], fallback: 1)

        #expect(result.midX == second.midX)
        #expect(result.midY == second.midY)
    }

    @Test("a display list that is empty, or shorter than expected, does not crash")
    func whenThereAreNoDisplays_thenAFrameStillComesBack() {
        #expect(frame(beside: nil, screens: []).size == Self.panel)
        #expect(Self.screen.contains(frame(beside: nil, fallback: 4)))
    }

    @Test("on a small display it never covers the switches, wherever the window is", arguments: [14, 100, 200, 309])
    func whenTheDisplayIsSmall_thenTheSwitchesStayClear(x: CGFloat) {
        let small = CGRect(x: 0, y: 70, width: 1024, height: 673)
        let window = CGRect(x: x, y: 90, width: 715, height: 625)
        let switches = CGRect(x: window.maxX - 90, y: window.minY, width: 90, height: window.height)

        let result = frame(beside: window, screens: [small])

        #expect(!result.intersects(switches))
        #expect(small.contains(result))
    }

    @Test("over the sidebar it keeps to the bottom, below the first rows of the list")
    func whenItCoversTheSidebar_thenAtTheBottom() {
        let small = CGRect(x: 0, y: 70, width: 1024, height: 673)
        let window = CGRect(x: 14, y: 90, width: 715, height: 625)

        #expect(frame(beside: window, screens: [small]).minY == window.minY)
    }
}
