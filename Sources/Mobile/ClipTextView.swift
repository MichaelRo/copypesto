// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI
import UIKit

/// Reaches the text view a `ClipTextView` draws: where its selection is, and a selection to make once it shows a
/// given text (the name of a question Make Question just made).
@MainActor
final class ClipTextHandle {
    fileprivate weak var textView: UITextView?
    private var pending: (text: String, range: NSRange)?
    private var pendingFocus = false

    fileprivate var hasBeenFocused = false

    func focus() {
        pendingFocus = true
        applyPendingFocus()
    }

    fileprivate func applyPendingFocus() {
        guard pendingFocus, let textView, textView.window != nil else { return }
        if textView.isFirstResponder || textView.becomeFirstResponder() {
            pendingFocus = false
            hasBeenFocused = true
        }
    }

    /// Where Make Question and Insert act in `text`: the view's selection while it shows that text and the person has
    /// put the caret in it, otherwise the end of the text (no view yet, or never touched).
    func selection(in text: String) -> NSRange {
        let end = NSRange(location: (text as NSString).length, length: 0)
        guard let textView, hasBeenFocused, textView.text == text else { return end }
        return textView.selectedRange
    }

    /// Selects `range` once the view shows `text`, now when it already does.
    func select(_ range: NSRange, whenShowing text: String) {
        pending = (text, range)
        applyPending()
    }

    fileprivate func applyPending() {
        guard let textView, let pending, textView.text == pending.text else { return }
        self.pending = nil
        hasBeenFocused = true
        guard NSMaxRange(pending.range) <= (textView.text as NSString).length else { return }
        if !textView.isFirstResponder { textView.becomeFirstResponder() }
        textView.selectedRange = pending.range
    }
}

/// What a `ClipTextView` last colored, so it colors again only when something changed.
private struct ClipTextDrawing: Equatable {
    let text: String
    let highlights: Bool
    let accent: UIColor
}

/// A clip's text typed into where it is shown (ADR 0016): a `UITextView`, so a snippet's questions, fills and
/// optional sections are drawn as they are typed on iOS 18 too, and its edit menu carries Make Question.
struct ClipTextView: UIViewRepresentable {
    @Binding var text: String
    var isLiteral = false
    /// Disables smart quotes and smart dashes while keeping autocorrect and sentence autocapitalization (D6).
    var disablesSmartTypography = false
    var monospaced = false
    var highlights = false
    var scrolls = false
    var identifier: String
    var accessibilityLabel = String(localized: "Text")
    var handle: ClipTextHandle?
    /// Make Question on the selection; nil leaves it out of the edit menu.
    var makeQuestion: ((NSRange) -> Void)?
    var onFocus: (Bool) -> Void = { _ in }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> UITextView {
        let view = FocusAwareTextView()
        view.onMoveToWindow = { [weak handle] in handle?.applyPendingFocus() }
        view.delegate = context.coordinator
        view.backgroundColor = .clear
        view.textContainerInset = Self.touchMargin
        view.textContainer.lineFragmentPadding = 0
        view.isScrollEnabled = scrolls
        view.adjustsFontForContentSizeCategory = true
        view.autocorrectionType = isLiteral ? .no : .default
        view.autocapitalizationType = isLiteral ? .none : .sentences
        view.smartQuotesType = (isLiteral || disablesSmartTypography) ? .no : .default
        view.smartDashesType = (isLiteral || disablesSmartTypography) ? .no : .default
        view.accessibilityIdentifier = identifier
        view.accessibilityLabel = accessibilityLabel
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.font = font
        view.text = text
        handle?.textView = view
        handle?.hasBeenFocused = false
        handle?.applyPendingFocus()
        context.coordinator.highlight(view, accent: accent(context))
        return view
    }

    func updateUIView(_ view: UITextView, context: Context) {
        context.coordinator.parent = self
        handle?.textView = view
        if let focusView = view as? FocusAwareTextView {
            focusView.onMoveToWindow = { [weak handle] in handle?.applyPendingFocus() }
        }
        view.isScrollEnabled = scrolls
        view.smartQuotesType = (isLiteral || disablesSmartTypography) ? .no : .default
        view.smartDashesType = (isLiteral || disablesSmartTypography) ? .no : .default
        context.coordinator.show(text, in: view)
        context.coordinator.highlight(view, accent: accent(context))
        handle?.applyPending()
        handle?.applyPendingFocus()
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView view: UITextView, context _: Context) -> CGSize? {
        guard !scrolls else { return nil }
        let width = proposal.width ?? 320
        let fit = view.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        return CGSize(width: width, height: max(fit.height, 22 + Self.touchMargin.top + Self.touchMargin.bottom))
    }

    /// Room inside the view around the text, which a caller takes back with `.padding(-touchMargin)` so the text sits
    /// where it would and a tap at its edge still lands in the view (the card's padding took it, and XCUITest taps a
    /// text view at its top edge).
    static let touchMargin = UIEdgeInsets(top: 8, left: 8, bottom: 8, right: 8)
    static let touchOutset = -touchMargin.top

    private var font: UIFont {
        // The body style's size at the default text size, scaled once by the person's setting.
        let defaultBodySize: CGFloat = 17
        let base = monospaced
            ? UIFont.monospacedSystemFont(ofSize: defaultBodySize, weight: .regular)
            : UIFont.systemFont(ofSize: defaultBodySize)
        return UIFontMetrics(forTextStyle: .body).scaledFont(for: base)
    }

    private func accent(_ context: Context) -> UIColor {
        UIColor(context.environment.pestoAccent)
    }

    @MainActor
    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: ClipTextView
        private var drawn: ClipTextDrawing?
        /// What the person typed that no refresh has shown back yet. A refresh can carry text one keystroke old: put
        /// back, it leaves the cursor a letter short, and what is typed next lands inside the word.
        private var typedAhead: String?

        init(_ parent: ClipTextView) {
            self.parent = parent
        }

        /// Shows a refresh's text. One that differs while typing is ahead of it is settled a turn later, against what
        /// the binding holds by then: an older refresh is ignored, a change made elsewhere is shown.
        func show(_ text: String, in view: UITextView) {
            guard view.text != text else {
                typedAhead = nil
                return
            }
            guard typedAhead == view.text else { return replace(with: text, in: view) }
            DispatchQueue.main.async { [weak self, weak view] in
                guard let self, let view, view.text != self.parent.text else { return }
                self.replace(with: self.parent.text, in: view)
                self.highlight(view, accent: self.drawn?.accent ?? .tintColor)
                self.parent.handle?.applyPending()
            }
        }

        private func replace(with text: String, in view: UITextView) {
            guard view.markedTextRange == nil else { return }
            typedAhead = nil
            let selection = view.selectedRange
            view.text = text
            // The typing undo would replay edits over text it never saw (Insert, Make Question, sync, Undo).
            view.undoManager?.removeAllActions()
            view.selectedRange = NSRange(location: min(selection.location, (text as NSString).length), length: 0)
        }

        func textViewDidChange(_ view: UITextView) {
            typedAhead = view.text
            parent.text = view.text
            highlight(view, accent: drawn?.accent ?? .tintColor)
        }

        func textViewDidBeginEditing(_: UITextView) {
            parent.handle?.hasBeenFocused = true
            parent.onFocus(true)
        }

        func textViewDidEndEditing(_: UITextView) {
            parent.onFocus(false)
        }

        func textView(
            _: UITextView, editMenuForTextIn range: NSRange, suggestedActions: [UIMenuElement]
        )
        -> UIMenu? {
            guard let makeQuestion = parent.makeQuestion, range.length > 0 else { return nil }
            let action = UIAction(
                title: String(localized: "Make Question"), image: UIImage(systemName: "questionmark.bubble")
            ) { _ in makeQuestion(range) }
            return UIMenu(children: suggestedActions + [action])
        }

        /// Colors the text from `SnippetHighlighting`, only when the text, the switch or the accent changed and never
        /// while a keyboard is composing (marked text).
        func highlight(_ view: UITextView, accent: UIColor) {
            let highlights = parent.highlights
            let next = ClipTextDrawing(text: view.text, highlights: highlights, accent: accent)
            if drawn == next { return }
            guard view.markedTextRange == nil else { return }
            // Plain text stays plain as it is typed (the typing attributes are plain): recoloring all of a long text on
            // every keystroke would lay it all out again.
            let wasPlain = drawn.map { !$0.highlights } ?? false
            drawn = next
            if !highlights, wasPlain { return }
            let storage = view.textStorage
            let whole = NSRange(location: 0, length: storage.length)
            storage.beginEditing()
            storage.addAttribute(.foregroundColor, value: UIColor.label, range: whole)
            storage.removeAttribute(.backgroundColor, range: whole)
            if highlights {
                for span in SnippetHighlighting.spans(in: storage.string) {
                    switch span.style {
                    case .question:
                        storage.addAttribute(.foregroundColor, value: accent, range: span.range)
                        storage.addAttribute(
                            .backgroundColor, value: accent.withAlphaComponent(0.14), range: span.range
                        )
                    case .fill, .optionalBody:
                        storage.addAttribute(.foregroundColor, value: UIColor.secondaryLabel, range: span.range)
                    }
                }
            }
            storage.endEditing()
            view.typingAttributes = [
                .font: view.font ?? UIFont.preferredFont(forTextStyle: .body),
                .foregroundColor: UIColor.label
            ]
        }
    }
}

private final class FocusAwareTextView: UITextView {
    var onMoveToWindow: (() -> Void)?

    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil {
            onMoveToWindow?()
        }
    }
}
