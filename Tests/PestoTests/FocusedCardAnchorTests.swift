// SPDX-License-Identifier: MIT
import AppKit
import Testing
@testable import Pesto

@Suite("The focused card's view for ⌘K")
@MainActor
struct FocusedCardAnchorTests {
    private func windowWithView() -> (NSWindow, NSView) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: 200), styleMask: [.borderless],
            backing: .buffered, defer: false
        )
        let live = NSView(frame: NSRect(x: 10, y: 10, width: 100, height: 100))
        window.contentView?.addSubview(live)
        return (window, live)
    }

    @Test("a view SwiftUI makes later and throws away does not hide the live one")
    func whenAThrowawayViewIsRegisteredAfter_thenTheLiveOneIsKept() {
        let (window, live) = windowWithView()
        let anchor = FocusedCardAnchor()
        anchor.register(live)

        autoreleasepool { anchor.register(NSView()) }

        #expect(anchor.liveView === live)
        #expect(anchor.isOnScreen)
        #expect(window.contentView != nil)
    }

    @Test("a view that is in no window is not something to open a menu on")
    func whenNoViewIsInAWindow_thenNone() {
        let anchor = FocusedCardAnchor()

        anchor.register(NSView())

        #expect(anchor.liveView == nil)
        #expect(!anchor.isOnScreen)
    }

    @Test("when two views are live, the one registered last is the focused card")
    func whenTwoAreLive_thenTheNewest() {
        let (_, first) = windowWithView()
        let (_, second) = windowWithView()
        let anchor = FocusedCardAnchor()

        anchor.register(first)
        anchor.register(second)

        #expect(anchor.liveView === second)
    }

    @Test("the click lands on the card, not in the middle of what is scrolled beside it")
    func whenTheCardIsOneOfMany_thenTheClickIsInsideIt() throws {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1440, height: 200), styleMask: [.borderless],
            backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        let first = NSView(frame: NSRect(x: 16, y: 10, width: 200, height: 180))
        first.clipsToBounds = false
        window.contentView?.addSubview(first)

        let point = try #require(FocusedCardAnchor.clickPoint(in: first))

        #expect(point == NSPoint(x: 116, y: 100))
    }

    @Test("a card half off the edge is clicked on the half that can be seen, and one scrolled away is not clicked")
    func whenPartlyOffScreen_thenTheSeenPart() throws {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 200), styleMask: [.borderless],
            backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        let half = NSView(frame: NSRect(x: 300, y: 0, width: 200, height: 200))
        let gone = NSView(frame: NSRect(x: 900, y: 0, width: 200, height: 200))
        window.contentView?.addSubview(half)
        window.contentView?.addSubview(gone)

        #expect(try #require(FocusedCardAnchor.clickPoint(in: half)).x == 350)
        #expect(FocusedCardAnchor.clickPoint(in: gone) == nil)
    }
}
