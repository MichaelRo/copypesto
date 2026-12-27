// SPDX-License-Identifier: MIT
import Testing
@testable import Pesto

@Suite("DemoShelf")
struct DemoShelfTests {
    private func played() -> DemoShelf {
        var demo = DemoShelf(clips: 4)
        for frame in [DemoShelf.Frame.keys, .shelf, .picking, .landed] {
            demo.play(frame)
        }
        return demo
    }

    @Test("it plays through once, then invites the person to try, until a clip has landed")
    func whenPlayed_thenItInvites() {
        var demo = played()
        #expect(demo.frame == .landed)
        #expect(demo.landed == 0)
        #expect(demo.invites)

        demo.paste(2)
        #expect(!demo.invites)
    }

    @Test("a click selects and pastes nothing; a double-click pastes that clip")
    func whenClicked_thenSelected_whenDoubleClicked_thenPasted() {
        var demo = played()

        demo.select(1)
        #expect(demo.selected == 1)
        #expect(demo.landed == 0)
        #expect(demo.pastes == 0)

        demo.paste(3)
        #expect(demo.selected == 3)
        #expect(demo.landed == 3)
    }

    @Test("the same clip pasted twice counts twice")
    func whenPastedAgain_thenItLandsAgain() {
        var demo = played()
        demo.paste(1)
        demo.paste(1)
        #expect(demo.pastes == 2)
    }

    @Test("before the shelf is up there is nothing to pick", arguments: [DemoShelf.Frame.writing, .keys])
    func whenTheShelfIsDown_thenNothingHappens(frame: DemoShelf.Frame) {
        var demo = DemoShelf(clips: 4, frame: frame)
        demo.select(1)
        demo.paste(1)
        #expect(demo == DemoShelf(clips: 4, frame: frame))
    }

    @Test("a click during the animation takes over, and the animation cannot take it back")
    func whenClickedEarly_thenTheAnimationStops() {
        var demo = DemoShelf(clips: 4, frame: .picking)
        demo.select(2)
        #expect(demo.frame == .shelf)
        demo.play(.landed)
        #expect(demo.frame == .shelf)
        demo.paste(2)
        #expect(demo.landed == 2)
        #expect(demo.frame == .landed)
    }

    @Test("the arrow keys stop at either end")
    func whenMovedPastTheEnd_thenItStays() {
        var demo = played()
        demo.move(by: -1)
        #expect(demo.selected == 0)
        for _ in 0..<9 {
            demo.move(by: 1)
        }
        #expect(demo.selected == 3)
    }
}
