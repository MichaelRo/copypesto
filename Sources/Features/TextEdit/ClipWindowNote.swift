// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// The Clip window's note: a labeled box under the chips that grows with the note, saved when it loses focus and when
/// the window closes, so a typed note is never lost.
struct ClipWindowNote: View {
    let item: ClipboardItem
    let editor: ClipEditor
    @Environment(AppState.self) private var appState
    @State private var note = ""
    @State private var baseline = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Note")
                .font(.subheadline.weight(.semibold))
                .pestoQuiet()
            TextField("Note", text: $note, prompt: Text("Add a note"), axis: .vertical)
                .lineLimit(1...8)
                .textFieldStyle(.plain)
                .padding(.horizontal, 10)
                .padding(.vertical, 7)
                .background(.primary.opacity(0.05), in: .rect(cornerRadius: 8, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.primary.opacity(0.10)))
                .focused($focused)
                .accessibilityIdentifier(AccessibilityID.clipInspectorNote)
        }
        .onAppear {
            note = item.userNote ?? ""
            baseline = note
        }
        .onChange(of: item.userNote) { _, stored in
            guard !focused, !ClipDetailsEdit.personChanged(note, from: baseline) else { return }
            note = stored ?? ""
            baseline = note
        }
        .onChange(of: focused) { _, isFocused in if !isFocused { save() } }
        .onDisappear(perform: save)
    }

    /// Saved only when the person changed it, the clip still exists and the history is not locked.
    private func save() {
        guard !item.isDeleted, item.modelContext != nil, !appState.isHistoryLockedNow(),
              ClipDetailsEdit.personChanged(note, from: baseline) else { return }
        let saved = ClipDetailsEdit.note(note)
        baseline = note
        guard saved != item.userNote else { return }
        editor.edit(item) { $0.userNote = saved }
    }
}
