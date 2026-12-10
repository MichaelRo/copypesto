// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// A snippet in the detail (ADR 0120): its card is its text, Insert ▾ sits under it (Make Snippet… under a clip that
/// can become one), and "When you copy" lists its questions while the text asks any.
extension ClipDetailView {
    func textEditor(_ item: ClipboardItem, stored: String, scrolls: Bool = false) -> ClipTextEditor {
        ClipTextEditor(
            item: item, stored: stored, scrolls: scrolls, startsFocused: scrolls, isActive: $textIsActive,
            handle: textHandle,
            makeQuestion: offersMakeQuestion(item) ? { range in makeQuestion(item, stored: stored, at: range) } : nil
        )
    }

    /// The text the card shows now: the draft while one is typed, else what the clip holds.
    func shownText(of item: ClipboardItem, stored: String) -> String {
        if let edit = library.textEdit, edit.clipID == item.id { return edit.draft }
        return stored
    }

    @ViewBuilder
    func snippetAccessory(_ item: ClipboardItem, stored: String?, concealment: CardConcealment) -> some View {
        if let stored, !concealment.isConcealed, appState.canEditText(item) {
            if item.isPinned {
                SnippetInsertMenu(
                    insert: { token in insert(token, into: item, stored: stored) },
                    makeQuestion: { makeQuestion(
                        item,
                        stored: stored,
                        at: textHandle.selection(in: shownText(of: item, stored: stored))
                    ) }
                )
                .disabled(isMakingQuestion)
            } else if appState.canMakeSnippet(item) {
                Button("Make Snippet\u{2026}", systemImage: "text.badge.plus") {
                    makeQuestion(
                        item,
                        stored: stored,
                        at: textHandle.selection(in: shownText(of: item, stored: stored))
                    )
                }
                .font(.subheadline)
                .disabled(isMakingQuestion)
                .accessibilityIdentifier(MobileAccessibilityID.makeSnippetButton)
            }
        }
    }

    @ViewBuilder
    func snippetQuestions(_ item: ClipboardItem, stored: String?, concealment: CardConcealment) -> some View {
        if let stored, item.isPinned, !concealment.isConcealed, appState.canEditText(item),
           SnippetEditPolicy.showsQuestions(shownText(of: item, stored: stored))
        {
            VStack(alignment: .leading, spacing: 8) {
                Text("When you copy")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.secondary)
                MobileSnippetQuestionList(
                    text: Binding(
                        get: { shownText(of: item, stored: stored) },
                        set: { library.type($0, in: item.id, original: stored, revision: item.contentHash) }
                    ),
                    onFocus: { place, focused in library.editingFocus(place, focused) }
                )
            }
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier(MobileAccessibilityID.snippetQuestions)
        }
    }

    private func offersMakeQuestion(_ item: ClipboardItem) -> Bool {
        item.isPinned || appState.canMakeSnippet(item)
    }

    private func insert(_ token: String, into item: ClipboardItem, stored: String) {
        let text = shownText(of: item, stored: stored)
        let step = SnippetDraft.inserting(token, into: text, at: textHandle.selection(in: text))
        library.type(step.text, in: item.id, original: stored, revision: item.contentHash)
        textHandle.select(NSRange(location: step.cursorLocation, length: 0), whenShowing: step.text)
    }

    /// Make Question (ADR 0120). A snippet's draft takes the question; a clip that is not one yet is made one in a
    /// single write that carries the draft, so the draft is handed over first and never saved twice.
    func makeQuestion(_ item: ClipboardItem, stored: String, at selection: NSRange) {
        guard !isMakingQuestion else { return }
        isMakingQuestion = true
        Task {
            defer { isMakingQuestion = false }
            await appState.pendingTextEditSave?.value
            let asked = shownText(of: item, stored: stored)
            let revision = library.textEdit?.clipID == item.id ? library.textEdit?.revision : item.contentHash
            guard let revision else { return }
            let made = await appState.makeQuestion(
                in: item, text: asked, revision: revision, selection: selection,
                isStillAsked: { shownText(of: item, stored: stored) == asked }
            )
            guard let made else { return }
            if item.isPinned {
                library.type(made.text, in: item.id, original: stored, revision: item.contentHash)
            } else {
                library.handOverTextEdit()
            }
            textHandle.select(made.nameRange, whenShowing: made.text)
        }
    }
}
