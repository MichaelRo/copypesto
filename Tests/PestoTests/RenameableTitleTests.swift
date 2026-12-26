// SPDX-License-Identifier: MIT
import AppKit
import SwiftUI
import Testing
@testable import Pesto

@Suite("A card's title")
@MainActor
struct RenameableTitleTests {
    @MainActor
    private final class Made {
        var count = 0
    }

    private struct TitleProbe: NSViewRepresentable {
        let made: Made

        func makeNSView(context _: Context) -> NSView {
            made.count += 1
            return NSView()
        }

        func updateNSView(_: NSView, context _: Context) {}
    }

    private func title(active: Bool, made: Made) -> AnyView {
        AnyView(RenameableTitle(isActive: active, rename: {}, content: {
            TitleProbe(made: made).frame(width: 80, height: 14)
        }))
    }

    @Test("moving focus on and off a card keeps its title, so no second one fades in beside it")
    func whenFocusMoves_thenTheTitleIsNotMadeAgain() {
        let made = Made()
        let hosting = SafeHostingView(rootView: title(active: false, made: made))
        hosting.frame = NSRect(x: 0, y: 0, width: 100, height: 20)
        let window = NSWindow(contentRect: hosting.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = hosting
        hosting.layoutSubtreeIfNeeded()
        #expect(made.count == 1)

        for active in [true, false, true] {
            hosting.rootView = title(active: active, made: made)
            hosting.layoutSubtreeIfNeeded()
        }

        #expect(made.count == 1)
        window.close()
    }
}
