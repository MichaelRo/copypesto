// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// The clip's text, typed into where the detail's card shows it (ADR 0117). It never takes focus by itself and has no
/// Save: typing starts a draft over the shown revision (`LibraryModel.type`), and leaving it (focus moving to the
/// title or the note, Done, another clip) saves through `MobileAppState.editText` with the Undo banner (ADR 0111). A
/// snippet's text draws its questions as they are typed, and its questions below count as the same place (ADR 0120).
struct ClipTextEditor: View {
    let item: ClipboardItem
    /// The text the clip holds now; the draft starts from it.
    let stored: String
    /// A very long text is edited in a box of its own height that scrolls, opened on request.
    var scrolls = false
    var startsFocused = false
    @Binding var isActive: Bool
    var handle: ClipTextHandle?
    /// Make Question on the selection from the edit menu; nil leaves it out.
    var makeQuestion: ((NSRange) -> Void)?

    static let focusPlace = "text"

    @Environment(LibraryModel.self) private var library
    @State private var shown: String

    init(
        item: ClipboardItem,
        stored: String,
        scrolls: Bool = false,
        startsFocused: Bool = false,
        isActive: Binding<Bool>,
        handle: ClipTextHandle? = nil,
        makeQuestion: ((NSRange) -> Void)? = nil
    ) {
        self.item = item
        self.stored = stored
        self.scrolls = scrolls
        self.startsFocused = startsFocused
        _isActive = isActive
        self.handle = handle
        self.makeQuestion = makeQuestion
        _shown = State(initialValue: stored)
    }

    private var isLiteral: Bool {
        item.type != .text
    }

    private var draft: String? {
        guard let edit = library.textEdit, edit.clipID == item.id else { return nil }
        return edit.draft
    }

    private func takeFocusRequest() {
        guard library.textFocusRequest == item.id else { return }
        library.textFocusRequest = nil
        handle?.select(NSRange(location: (shown as NSString).length, length: 0), whenShowing: shown)
    }

    var body: some View {
        ClipTextView(
            text: $shown, isLiteral: isLiteral, monospaced: isLiteral && item.type != .url,
            highlights: item.isPinned, scrolls: scrolls, identifier: MobileAccessibilityID.textEditor,
            handle: handle, makeQuestion: makeQuestion
        ) { focused in
            isActive = focused
            library.editingFocus(Self.focusPlace, focused)
            if !focused, shown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { shown = stored }
        }
        .frame(minHeight: scrolls ? 336 : 38, maxHeight: scrolls ? 436 : nil)
        .padding(ClipTextView.touchOutset)
        .onAppear {
            if let edit = library.textEdit, edit.clipID == item.id, edit.revision == item.contentHash {
                shown = edit.draft
            }
            takeFocusRequest()
            if startsFocused { handle?.select(NSRange(location: 0, length: 0), whenShowing: shown) }
        }
        .onChange(of: library.textFocusRequest) { takeFocusRequest() }
        .onChange(of: shown) { _, text in
            library.type(text, in: item.id, original: stored, revision: item.contentHash)
        }
        // The questions below and Insert ▾ change the draft too.
        .onChange(of: draft) { _, latest in
            if let latest, latest != shown { shown = latest }
        }
        // With no draft, nothing typed here differs from what was stored: show what the clip holds now (Undo, sync,
        // Make Question turning it into a snippet).
        .onChange(of: stored) { _, latest in
            if draft == nil { shown = latest }
        }
    }
}
