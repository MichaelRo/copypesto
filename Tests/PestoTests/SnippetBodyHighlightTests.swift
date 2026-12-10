// SPDX-License-Identifier: MIT
import AppKit
import SwiftUI
import Testing
@testable import Pesto

@Suite("The snippet text's coloring leaves alone what it must (ADR 0120)")
@MainActor
struct SnippetBodyHighlightTests {
    private func coordinator(highlights: Bool) -> (SnippetBodyEditor.Coordinator, NSTextView) {
        let view = NSTextView()
        view.string = "Hi {{input:Name}}"
        let coordinator = SnippetBodyEditor.Coordinator(text: .constant(view.string))
        coordinator.textView = view
        coordinator.highlights = highlights
        coordinator.highlight()
        return (coordinator, view)
    }

    private func mark(_ view: NSTextView) {
        view.textStorage?.addAttribute(.backgroundColor, value: NSColor.red, range: NSRange(location: 0, length: 2))
    }

    private func isMarked(_ view: NSTextView) -> Bool {
        view.textStorage?.attribute(.backgroundColor, at: 0, effectiveRange: nil) as? NSColor == .red
    }

    @Test("a plain clip is not colored again on every change")
    func whenPlainAndAlreadyDrawn_thenNothingIsRepainted() {
        let (coordinator, view) = coordinator(highlights: false)
        mark(view)

        coordinator.highlight()

        #expect(isMarked(view))
    }

    @Test("nothing is repainted while a keyboard is composing")
    func whenTextIsMarked_thenNothingIsRepainted() {
        let (coordinator, view) = coordinator(highlights: true)
        view.setMarkedText("ka", selectedRange: NSRange(location: 2, length: 0), replacementRange: NSRange(
            location: (view.string as NSString).length, length: 0
        ))
        mark(view)

        coordinator.highlight()

        #expect(view.hasMarkedText())
        #expect(isMarked(view))
    }
}
