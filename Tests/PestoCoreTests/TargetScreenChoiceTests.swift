// SPDX-License-Identifier: MIT
import CoreGraphics
import Testing
@testable import PestoCore

@Suite("Which display Pesto's windows use")
struct TargetScreenChoiceTests {
    private let left = CGRect(x: 0, y: 0, width: 1440, height: 900)
    private let right = CGRect(x: 1440, y: 0, width: 1920, height: 1080)

    @Test("the display of the app being pasted into wins over the pointer")
    func whenTheTargetIsOnTheLeft_thenLeftEvenIfThePointerIsOnTheRight() {
        let index = TargetScreenChoice.index(
            windowCenter: CGPoint(x: 700, y: 400), pointer: CGPoint(x: 2000, y: 500), screenFrames: [left, right]
        )

        #expect(index == 0)
    }

    @Test("with no window to go by, the display under the pointer")
    func whenNoWindow_thenThePointer() {
        let index = TargetScreenChoice.index(
            windowCenter: nil, pointer: CGPoint(x: 2000, y: 500), screenFrames: [left, right]
        )

        #expect(index == 1)
    }

    @Test("a window centered outside every display, and a pointer outside too, fall back to the first display")
    func whenNothingMatches_thenTheFirst() {
        let index = TargetScreenChoice.index(
            windowCenter: CGPoint(x: -5000, y: 0), pointer: CGPoint(x: -5000, y: 0), screenFrames: [left, right]
        )

        #expect(index == 0)
    }

    @Test("no displays means no answer")
    func whenNoScreens_thenNil() {
        #expect(TargetScreenChoice.index(windowCenter: nil, pointer: .zero, screenFrames: []) == nil)
    }

    @Test("a pointer resting on the shared edge of stacked or side-by-side displays still picks that display")
    func whenPointerOnScreenBoundaryEdge_thenScreenIsStillMatched() {
        let bottom = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let top = CGRect(x: 0, y: 900, width: 1440, height: 900)

        // Exact top edge of the upper display (maxY == 1800, excluded by half-open CGRect.contains).
        #expect(TargetScreenChoice.index(
            windowCenter: nil, pointer: CGPoint(x: 720, y: 1800), screenFrames: [bottom, top]
        ) == 1)

        // Exact right edge of the right display (maxX == 3360).
        #expect(TargetScreenChoice.index(
            windowCenter: nil, pointer: CGPoint(x: 3360, y: 500), screenFrames: [left, right]
        ) == 1)

        // Strict interior on the second display wins over the shared boundary edge of the first display.
        #expect(TargetScreenChoice.index(
            windowCenter: nil, pointer: CGPoint(x: 1440, y: 500), screenFrames: [left, right]
        ) == 1)
    }
}
