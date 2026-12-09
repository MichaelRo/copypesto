// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// The clip's text, typed into where the detail's card shows it (ADR 0116). It never takes focus by itself and has no
/// Save: typing starts a draft over the shown revision (`LibraryModel.type`), and leaving it (focus moving to the
/// title or the note, Done, another clip) saves through `MobileAppState.editText` with the Undo banner (ADR 0111).
struct ClipTextEditor: View {
    let item: ClipboardItem
    /// The text the clip holds now; the draft starts from it.
    let stored: String
    /// A very long text is edited in a box of its own height that scrolls, opened on request.
    var scrolls = false
    var startsFocused = false
    @Binding var isActive: Bool

    @Environment(LibraryModel.self) private var library
    @State private var shown: String
    @FocusState private var isFocused: Bool

    init(
        item: ClipboardItem,
        stored: String,
        scrolls: Bool = false,
        startsFocused: Bool = false,
        isActive: Binding<Bool>
    ) {
        self.item = item
        self.stored = stored
        self.scrolls = scrolls
        self.startsFocused = startsFocused
        _isActive = isActive
        _shown = State(initialValue: stored)
    }

    private var isLiteral: Bool {
        item.type != .text
    }

    private func takeFocusRequest() {
        guard library.textFocusRequest == item.id else { return }
        library.textFocusRequest = nil
        isFocused = true
    }

    var body: some View {
        TextEditor(text: $shown)
            .font(isLiteral && item.type != .url ? .body.monospaced() : .body)
            .autocorrectionDisabled(isLiteral)
            .textInputAutocapitalization(isLiteral ? .never : .sentences)
            .scrollContentBackground(.hidden)
            .scrollDisabled(!scrolls)
            .frame(minHeight: scrolls ? 320 : 44, maxHeight: scrolls ? 420 : nil)
            .fixedSize(horizontal: false, vertical: !scrolls)
            // TextEditor's own inset; the card already pads its content.
            .padding(.horizontal, -5)
            .padding(.vertical, -8)
            .focused($isFocused)
            .accessibilityLabel(Text("Text"))
            .accessibilityIdentifier(MobileAccessibilityID.textEditor)
            .onAppear {
                if let edit = library.textEdit, edit.clipID == item.id, edit.revision == item.contentHash {
                    shown = edit.draft
                }
                takeFocusRequest()
                if startsFocused { isFocused = true }
            }
            .onChange(of: library.textFocusRequest) { takeFocusRequest() }
            .onChange(of: shown) { _, text in
                library.type(text, in: item.id, original: stored, revision: item.contentHash)
            }
            .onChange(of: stored) { _, latest in
                if !isFocused, library.textEdit?.clipID != item.id { shown = latest }
            }
            .onChange(of: isFocused) { wasFocused, focused in
                isActive = focused
                guard wasFocused, !focused else { return }
                library.finishTextEdit()
                if shown.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { shown = stored }
            }
    }
}
