// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SwiftUI

/// A small plain-text field that handles the editing keys itself: ⌘V has to work here even while Pesto has no Edit
/// menu of its own. Tab leaves it, so it never traps the keyboard.
struct OnboardingPracticeField: NSViewRepresentable {
    @Binding var text: String
    let focusRequest: Int
    let onPaste: (WelcomePractice.Clip) -> Void
    let onFocus: (Bool) -> Void
    let onReturn: (() -> Void)?

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let view = PracticeTextView(frame: .zero)
        view.delegate = context.coordinator
        pass(to: view)
        view.isRichText = false
        view.importsGraphics = false
        // What lands is set from outside, which leaves older undo steps pointing past its end.
        view.allowsUndo = false
        view.drawsBackground = false
        view.font = .preferredFont(forTextStyle: .body)
        view.textContainerInset = NSSize(width: 7, height: 10)
        view.isVerticallyResizable = true
        view.autoresizingMask = [.width]
        view.textContainer?.widthTracksTextView = true
        view.setAccessibilityLabel(String(localized: "Practice field. Your clip lands here."))
        view.setAccessibilityIdentifier(AccessibilityID.onboardingPracticeField)
        let scroll = NSScrollView()
        scroll.documentView = view
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        guard let view = scroll.documentView as? PracticeTextView else { return }
        context.coordinator.text = $text
        pass(to: view)
        if view.string != text {
            view.string = text
            view.setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
        }
        guard context.coordinator.servedFocusRequest != focusRequest else { return }
        context.coordinator.servedFocusRequest = focusRequest
        // The view has no window during its first update.
        Task { @MainActor in view.window?.makeFirstResponder(view) }
    }

    private func pass(to view: PracticeTextView) {
        view.onPaste = onPaste
        view.onFocus = onFocus
        view.onReturn = onReturn
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var text: Binding<String>
        var servedFocusRequest: Int?

        init(text: Binding<String>) {
            self.text = text
        }

        func textDidChange(_ notification: Notification) {
            guard let view = notification.object as? NSTextView else { return }
            text.wrappedValue = view.string
        }
    }
}

final class PracticeTextView: NSTextView {
    var onPaste: ((WelcomePractice.Clip) -> Void)?
    var onFocus: ((Bool) -> Void)?
    var onReturn: (() -> Void)?

    override func becomeFirstResponder() -> Bool {
        let accepted = super.becomeFirstResponder()
        if accepted { onFocus?(true) }
        return accepted
    }

    override func resignFirstResponder() -> Bool {
        let accepted = super.resignFirstResponder()
        if accepted { onFocus?(false) }
        return accepted
    }

    override func insertNewline(_ sender: Any?) {
        guard let onReturn else { return super.insertNewline(sender) }
        onReturn()
    }

    /// NSText's own paste, copy and cut use the system's clipboard and know nothing of Pesto's protected writes.
    override func paste(_: Any?) {
        let board = AppPasteboard.general
        guard !(board.types ?? []).isEmpty else { return }
        guard !AppState.isProtected(board) else { return onPaste?(.covered) ?? () }
        guard let clip = board.string(forType: .string) else { return onPaste?(.withoutText) ?? () }
        insertText(clip, replacementRange: selectedRange())
        onPaste?(.text(string))
    }

    override func pasteAsPlainText(_ sender: Any?) {
        paste(sender)
    }

    override func copy(_: Any?) {
        let range = selectedRange()
        guard range.length > 0 else { return }
        AppPasteboard.withBoardLock {
            AppState.beginWrite(on: AppPasteboard.general, protected: false)
            _ = AppPasteboard.general.setString((string as NSString).substring(with: range), forType: .string)
        }
    }

    override func cut(_ sender: Any?) {
        guard selectedRange().length > 0 else { return }
        copy(sender)
        insertText("", replacementRange: selectedRange())
    }

    override func insertTab(_: Any?) {
        window?.selectNextKeyView(self)
    }

    override func insertBacktab(_: Any?) {
        window?.selectPreviousKeyView(self)
    }

    /// AppKit offers a key equivalent to every view in the window, so this acts only while the field has the keyboard.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let isCommandOnly = event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command
        guard event.type == .keyDown, isCommandOnly, window?.firstResponder === self else {
            return super.performKeyEquivalent(with: event)
        }
        switch event.charactersIgnoringModifiers?.lowercased() {
        case "v": paste(nil)
        case "c": copy(nil)
        case "x": cut(nil)
        case "a": selectAll(nil)
        default: return super.performKeyEquivalent(with: event)
        }
        return true
    }
}
