// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SwiftUI

// MARK: - Note popover

struct NotePopover: View {
    @Binding var noteText: String
    var onRemove: (() -> Void)?
    var onSave: () -> Void

    init(noteText: Binding<String>, onRemove: (() -> Void)? = nil, onSave: @escaping () -> Void) {
        _noteText = noteText
        self.onRemove = onRemove
        self.onSave = onSave
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Note")
                .scaledFont(size: 12, weight: .semibold, maxScale: 1.3)
                .pestoQuiet()
            // Text size capped: the editor has a fixed 220x80 frame.
            TextEditor(text: $noteText)
                .scaledFont(size: 12, maxScale: 1.3)
                .frame(width: 220, height: 80)
                .scrollContentBackground(.hidden)
                .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 6))
            HStack {
                if let onRemove {
                    Button("Remove", role: .destructive, action: onRemove)
                        .buttonStyle(.plain)
                        .pestoQuiet()
                        .pestoHitTarget()
                }
                Spacer()
                Button("Save", action: onSave)
                    .buttonStyle(.pestoProminent)
                    .controlSize(.small)
            }
        }
        .padding(14)
    }
}

// MARK: - Tag popover

struct TagPopover: View {
    @Binding var tagText: String
    var onAdd: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            TextField("Tag name", text: $tagText)
                .frame(width: 150)
                .textFieldStyle(.roundedBorder)
                // Text size capped: the field has a fixed 150pt width.
                .scaledFont(size: 12, maxScale: 1.3)
                .onSubmit(onAdd)
            Button("Add", action: onAdd)
                .buttonStyle(.pestoProminent)
                .controlSize(.small)
                .disabled(tagText.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .padding(12)
    }
}
