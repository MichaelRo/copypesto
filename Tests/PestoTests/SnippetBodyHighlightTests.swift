// SPDX-License-Identifier: MIT
import AppKit
import SwiftUI
import Testing
@testable import Pesto

@Suite("The snippet text's coloring leaves alone what it must (ADR 0016)")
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

    @Test("SnippetBodyEditor copies plain text, exits tokens on Return, and uses natural RTL paragraph direction")
    func whenEditorHosted_thenPlainTextCopyReturnExitAndNaturalDirectionWork() throws {
        var text = "Hi {{input:name}} there"
        var insertion: SnippetInsertionRequest?
        let editor = SnippetBodyEditor(
            text: Binding(get: { text }, set: { text = $0 }),
            pendingInsertion: Binding(get: { insertion }, set: { insertion = $0 }),
            focusOnAppear: false,
            accent: .controlAccentColor
        )
        let host = SafeHostingView(pesto: editor)
        host.frame = NSRect(x: 0, y: 0, width: 320, height: 140)
        host.layoutSubtreeIfNeeded()

        let textView = try #require(Self.findTextView(in: host))
        #expect(textView.defaultParagraphStyle?.baseWritingDirection == .natural)
        #expect(textView.alignment == .natural)

        // B49: writing selection via `writablePasteboardTypes` (what `copy(_:)` uses) writes UTF-8 plain text.
        textView.setSelectedRange(NSRange(location: 0, length: 2))
        let pasteboard = NSPasteboard.withUniqueName()
        defer { pasteboard.releaseGlobally() }
        let wrote = textView.writeSelection(to: pasteboard, types: textView.writablePasteboardTypes)
        #expect(wrote)
        #expect(pasteboard.string(forType: .string) == "Hi")
        #expect(pasteboard.data(forType: .rtf) == nil)

        // B32: Return while selecting the question name moves caret right after `}}` without inserting a newline.
        let nameRange = (textView.string as NSString).range(of: "name")
        let tokenRange = (textView.string as NSString).range(of: "{{input:name}}")
        textView.setSelectedRange(nameRange)
        textView.insertNewline(nil)
        #expect(textView.string == "Hi {{input:name}} there")
        #expect(textView.selectedRange() == NSRange(location: NSMaxRange(tokenRange), length: 0))

        // Outside a token, Return inserts a normal newline.
        textView.insertNewline(nil)
        #expect(textView.string == "Hi {{input:name}}\n there")
    }

    private static func findTextView(in view: NSView) -> NSTextView? {
        if let tv = view as? NSTextView { return tv }
        for subview in view.subviews {
            if let found = findTextView(in: subview) { return found }
        }
        return nil
    }
}
