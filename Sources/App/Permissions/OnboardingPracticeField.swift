// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SwiftUI

/// A small plain-text field that handles the editing keys itself: ⌘V has to work here even while Pesto has no Edit
/// menu of its own. Tab leaves it, so it never traps the keyboard.
struct OnboardingPracticeField: NSViewRepresentable {
    @Binding var text: String
    let focusRequest: Int
    let onPaste: (String?) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let view = PracticeTextView(frame: .zero)
        view.delegate = context.coordinator
        view.onPaste = onPaste
        view.isRichText = false
        view.importsGraphics = false
        view.allowsUndo = true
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
        view.onPaste = onPaste
        if view.string != text {
            view.string = text
            view.setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
        }
        guard context.coordinator.servedFocusRequest != focusRequest else { return }
        context.coordinator.servedFocusRequest = focusRequest
        // The view has no window during its first update.
        Task { @MainActor in view.window?.makeFirstResponder(view) }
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
    var onPaste: ((String?) -> Void)?

    override func paste(_ sender: Any?) {
        let board = AppPasteboard.general
        let clip = board.string(forType: .string)
        guard clip != nil || !(board.types ?? []).isEmpty else { return }
        pasteAsPlainText(sender)
        onPaste?(clip == nil ? nil : string)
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
        case "z": undoManager?.undo()
        default: return super.performKeyEquivalent(with: event)
        }
        return true
    }
}
