// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// The clip's text as an editor, opened by Edit Text in the detail, so that outside it a tap on the text still selects.
/// There is no Save: leaving it (focus moving away, Done, another clip) saves through `MobileAppState.editText`
/// (sealed, judged again), and the Undo banner takes the change back (ADR 0111).
struct ClipTextEditor: View {
    let item: ClipboardItem
    let onFinish: () -> Void

    @Environment(MobileAppState.self) private var appState
    @Binding var draft: String
    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextEditor(text: $draft)
                .font(item.type == .code || item.type == .color ? .body.monospaced() : .body)
                .scrollContentBackground(.hidden)
                .frame(minHeight: 140)
                .padding(8)
                .background(Color.primary.opacity(0.05), in: .rect(cornerRadius: 12, style: .continuous))
                .focused($isFocused)
                .accessibilityIdentifier(MobileAccessibilityID.textEditor)
            if let notice = appState.notice, notice.isProblem {
                Label(notice.text, systemImage: "exclamationmark.circle")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .onAppear { isFocused = true }
        .onChange(of: isFocused) { wasFocused, focused in
            if wasFocused, !focused { onFinish() }
        }
    }
}
