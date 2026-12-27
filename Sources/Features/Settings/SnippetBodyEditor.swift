// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SwiftUI

/// The Clip window's way into its text view: the selection Make Snippet… works on, and selecting a question's name.
@MainActor
final class SnippetTextHandle {
    fileprivate weak var textView: NSTextView?

    var selectedRange: NSRange {
        textView?.selectedRange() ?? NSRange(location: NSNotFound, length: 0)
    }

    func focus() {
        guard let textView else { return }
        textView.window?.makeFirstResponder(textView)
    }

    /// Shows `text` at once, as one step ⌘Z in the text takes back (the binding catches up on the next update), and
    /// selects `range` in it.
    func show(_ text: String, selecting range: NSRange) {
        guard let textView else { return }
        let whole = NSRange(location: 0, length: (textView.string as NSString).length)
        if textView.string != text, textView.shouldChangeText(in: whole, replacementString: text) {
            textView.replaceCharacters(in: whole, with: text)
            textView.didChangeText()
        }
        textView.window?.makeFirstResponder(textView)
        let length = (text as NSString).length
        guard NSMaxRange(range) <= length else { return }
        textView.setSelectedRange(range)
        textView.scrollRangeToVisible(range)
    }
}

/// The text of a snippet, and in the Clip window of any text clip (ADR 0016): plain text, with a snippet's questions
/// in the accent, the fills from the Mac quiet and an optional section dimmed.
struct SnippetBodyEditor: NSViewRepresentable {
    @Binding var text: String
    @Binding var pendingInsertion: SnippetInsertionRequest?
    let focusOnAppear: Bool
    let accent: NSColor
    var font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
    var highlights = true
    var identifier = AccessibilityID.snippetTextEditor
    var handle: SnippetTextHandle?
    var onFocus: ((Bool) -> Void)?
    /// Make Question in the text's context menu, on the selection (ADR 0016); nil leaves it out.
    var makeQuestion: ((NSRange) -> Void)?

    private static var naturalParagraphStyle: NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.baseWritingDirection = .natural
        style.alignment = .natural
        return style
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(text: $text)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder

        let textView = UndoableSnippetTextView()
        textView.delegate = context.coordinator
        textView.drawsBackground = false
        textView.isRichText = false
        textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.font = font
        textView.textColor = .labelColor
        let paragraphStyle = Self.naturalParagraphStyle
        textView.defaultParagraphStyle = paragraphStyle
        textView.alignment = .natural
        textView.typingAttributes[.paragraphStyle] = paragraphStyle
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.containerSize = NSSize(
            width: scrollView.contentSize.width,
            height: .greatestFiniteMagnitude
        )
        textView.setAccessibilityIdentifier(identifier)
        textView.onFocus = onFocus
        textView.makeQuestion = makeQuestion
        handle?.textView = textView
        textView.string = text
        textView.setSelectedRange(NSRange(location: (text as NSString).length, length: 0))
        textView.focusOnFirstWindowMove = focusOnAppear

        scrollView.documentView = textView
        context.coordinator.textView = textView
        context.coordinator.accent = accent
        context.coordinator.highlights = highlights
        context.coordinator.highlight()
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? UndoableSnippetTextView else { return }
        context.coordinator.textBinding = $text
        context.coordinator.accent = accent
        context.coordinator.highlights = highlights
        textView.onFocus = onFocus
        textView.makeQuestion = makeQuestion
        handle?.textView = textView
        if textView.font != font { textView.font = font }
        if context.coordinator.pendingString == nil, textView.string != text {
            let previousRange = textView.selectedRange()
            // Text set from outside (a reload after Undo or sync) is not a step of this view's undo: the old steps'
            // ranges would no longer match it, and ⌘Z would garble the text.
            context.coordinator.textUndo.removeAllActions()
            textView.string = text
            let clampedLocation = min(previousRange.location, (text as NSString).length)
            textView.setSelectedRange(NSRange(location: clampedLocation, length: 0))
        }
        if let insertion = pendingInsertion, context.coordinator.lastInsertionID != insertion.id {
            context.coordinator.lastInsertionID = insertion.id
            let step = SnippetDraft.inserting(insertion.token, into: textView.string, at: textView.selectedRange())
            if textView.shouldChangeText(in: step.clampedRange, replacementString: insertion.token) {
                textView.replaceCharacters(in: step.clampedRange, with: insertion.token)
                textView.didChangeText()
                textView.setSelectedRange(NSRange(location: step.cursorLocation, length: 0))
                let newText = textView.string
                DispatchQueue.main.async {
                    context.coordinator.textBinding.wrappedValue = newText
                }
            }
            textView.window?.makeFirstResponder(textView)
        }
        context.coordinator.highlight()
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var textBinding: Binding<String>
        weak var textView: NSTextView?
        var lastInsertionID: UUID?
        /// What the person has typed that the binding has not caught up with: a refresh with the older text must not
        /// overwrite it, or fast typing loses characters.
        var pendingString: String?
        var accent = NSColor.labelColor
        var highlights = true
        private var isDrawnPlain = false
        /// The text's own undo, apart from the window's, so it can be emptied when the text is replaced from outside.
        let textUndo = UndoManager()
        private static let optionalSection = try? NSRegularExpression(
            pattern: #"\{\{optional:[^}\n]*\}\}([\s\S]*?)\{\{/optional\}\}"#
        )

        init(text: Binding<String>) {
            textBinding = text
        }

        /// Colors the questions with the accent and the fills from the Mac quietly, so the text shows what is asked.
        func highlight() {
            // Repainting while a keyboard composes would strip the marked text's own styling.
            guard let textView, !textView.hasMarkedText(), let storage = textView.textStorage else { return }
            // Plain text stays plain as it is typed: repainting all of a long clip on every keystroke would be waste.
            if !highlights, isDrawnPlain { return }
            isDrawnPlain = !highlights
            textView.typingAttributes[.foregroundColor] = NSColor.labelColor
            textView.typingAttributes[.backgroundColor] = nil
            let whole = NSRange(location: 0, length: storage.length)
            storage.beginEditing()
            storage.addAttribute(.foregroundColor, value: NSColor.labelColor, range: whole)
            storage.removeAttribute(.backgroundColor, range: whole)
            guard highlights else {
                storage.endEditing()
                return
            }
            for section in Self.optionalSection?.matches(in: storage.string, range: whole) ?? [] {
                storage.addAttribute(.foregroundColor, value: NSColor.secondaryLabelColor, range: section.range(at: 1))
            }
            for item in FillInParser.highlights(in: storage.string) {
                switch item.kind {
                case .question:
                    storage.addAttribute(.foregroundColor, value: accent, range: item.range)
                    storage.addAttribute(.backgroundColor, value: accent.withAlphaComponent(0.14), range: item.range)
                case .fill:
                    storage.addAttribute(.foregroundColor, value: NSColor.secondaryLabelColor, range: item.range)
                }
            }
            storage.endEditing()
        }

        func undoManager(for _: NSTextView) -> UndoManager? {
            textUndo
        }

        func textDidChange(_ notification: Notification) {
            guard let tv = notification.object as? NSTextView else { return }
            highlight()
            let string = tv.string
            pendingString = string
            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                if self.textBinding.wrappedValue != string {
                    self.textBinding.wrappedValue = string
                }
                if self.pendingString == string { self.pendingString = nil }
            }
        }
    }
}

private final class UndoableSnippetTextView: NSTextView {
    var focusOnFirstWindowMove = false
    var onFocus: ((Bool) -> Void)?
    var makeQuestion: ((NSRange) -> Void)?

    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        if became { onFocus?(true) }
        return became
    }

    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned { onFocus?(false) }
        return resigned
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = super.menu(for: event) ?? NSMenu()
        guard makeQuestion != nil, isEditable else { return menu }
        let item = NSMenuItem(
            title: String(localized: "Make Question"), action: #selector(makeQuestionFromMenu),
            keyEquivalent: MakeQuestionKey.character
        )
        item.keyEquivalentModifierMask = MakeQuestionKey.modifiers
        item.target = self
        item.setAccessibilityIdentifier(AccessibilityID.makeQuestionMenuItem)
        menu.insertItem(item, at: 0)
        menu.insertItem(.separator(), at: 1)
        return menu
    }

    @objc
    private func makeQuestionFromMenu() {
        makeQuestion?(selectedRange())
    }

    override func insertNewline(_ sender: Any?) {
        if !hasMarkedText(),
           let exit = SnippetEditPolicy.tokenExitLocation(for: selectedRange(), in: string)
        {
            setSelectedRange(NSRange(location: exit, length: 0))
            return
        }
        super.insertNewline(sender)
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if focusOnFirstWindowMove, let window {
            focusOnFirstWindowMove = false
            window.makeFirstResponder(self)
        }
    }

    /// AppKit offers a key equivalent to every view in the window, so this acts only while the text has the keyboard:
    /// otherwise ⌘V in the title or a question would paste into the text.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard event.type == .keyDown, window?.firstResponder === self else {
            return super.performKeyEquivalent(with: event)
        }
        if makeQuestion != nil, isEditable, MakeQuestionKey.matches(event) {
            makeQuestion?(selectedRange())
            return true
        }
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let key = event.charactersIgnoringModifiers?.lowercased()
        if flags == .command {
            switch key {
            case "z":
                undoManager?.undo()
                return true
            case "x":
                cut(nil)
                return true
            case "c":
                copy(nil)
                return true
            case "v":
                paste(nil)
                return true
            case "a":
                selectAll(nil)
                return true
            default:
                break
            }
        } else if flags == [.command, .shift], key == "z" {
            undoManager?.redo()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

/// ⌥⌘/ (the "?" key) makes a question from the selection (ADR 0016); neither macOS nor a text view uses it.
enum MakeQuestionKey {
    static let character = "/"
    static let modifiers: NSEvent.ModifierFlags = [.command, .option]

    static func matches(_ event: NSEvent) -> Bool {
        event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.capsLock, .numericPad, .function])
            == modifiers && event.charactersIgnoringModifiers == character
    }
}
