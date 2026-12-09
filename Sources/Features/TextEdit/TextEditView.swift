// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// The Clip window's one column (ADR 0118): the title with the ••• menu, the clip drawn as its card, its properties
/// as chips and the note. The text is typed in place and saved when the keyboard leaves it, on ⌘S and when the window
/// closes; there is no Save button. A clip whose text is not editable (a picture, a file, a hidden secret) shows
/// through `ClipInspectorPreview`. Make Snippet turns the card into the snippet editor (ADR 0075).
struct TextEditView: View {
    @Bindable var model: TextEditModel
    let item: ClipboardItem?
    let editor: ClipEditor?
    var collections: [Pinboard] = []
    var showsPreview = true
    var showsPersonalDetails = true
    @Environment(AppState.self) private var appState
    @Environment(\.calendar) private var calendar
    @Environment(\.locale) private var locale
    @AppStorage(Setting.screenSharingPrivacy) private var screenSharingPrivacy: Bool
    @AppStorage(Setting.nsfwMode) private var nsfwModeRaw: String
    @FocusState private var editorFocused: Bool
    @FocusState private var titleFocused: Bool
    @State private var title = ""
    @State private var titleBaseline = ""

    private var isCovered: Bool {
        appState.isContentCovered(screenSharingPrivacy: screenSharingPrivacy)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // The snippet editor names the snippet itself.
            if model.snippetDraft == nil { titleRow }
            if let snippet = model.snippetDraft {
                snippetPane(snippet)
            } else {
                ClipWindowCard(
                    item: item, isFocused: editorFocused && model.isEditable, facts: facts,
                    snippetTitle: isCovered ? nil : snippetTitle, onSnippet: { model.beginSnippet(title: title) },
                    content: { content }
                )
                .frame(minHeight: 140)
                .layoutPriority(1)
            }
            if let message = model.message {
                Label(message, systemImage: "exclamationmark.circle")
                    .pestoCaption()
                    .accessibilityIdentifier(AccessibilityID.textEditMessage)
            }
            if let item, let editor, model.snippetDraft == nil {
                ClipWindowChips(item: item, editor: editor, collections: collections, report: model.say)
                if showsPersonalDetails { ClipWindowNote(item: item, editor: editor) }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 34)
        .padding(.bottom, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            // ⌘S saves and keeps the window open; ⌘Return saves and closes (Esc, ⌘W and the close button do too).
            Group {
                Button("Save") { Task { await model.saveIfChanged() } }
                    .keyboardShortcut("s", modifiers: .command)
                Button("Done") { Task { await model.closeKeepingEdits() } }
                    .keyboardShortcut(.return, modifiers: .command)
            }
            .disabled(!model.isEditable || isCovered || model.snippetDraft != nil)
            .opacity(0)
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
        }
        .onAppear {
            title = item?.customTitle ?? ""
            titleBaseline = title
        }
        .onChange(of: item?.customTitle) { _, stored in
            // Renamed elsewhere (the card, sync) while untouched here: show the new title.
            guard !titleFocused, !ClipDetailsEdit.personChanged(title, from: titleBaseline) else { return }
            title = stored ?? ""
            titleBaseline = title
        }
        .onChange(of: titleFocused) { _, isFocused in if !isFocused { saveTitle() } }
        .onChange(of: editorFocused) { wasFocused, isFocused in
            if wasFocused, !isFocused { Task { await model.saveIfChanged(quietly: true) } }
        }
        .onChange(of: item?.sensitivityRaw != nil) { _, isSecret in followSecrecy(isSecret) }
        .onDisappear(perform: saveTitle)
        .task(id: model.clipID) {
            // Edit Text puts the keyboard in the text; Show Details (⌘I) opens with nothing focused.
            guard model.isEditable, model.focusesText else { return }
            try? await Task.sleep(for: .milliseconds(80))
            editorFocused = true
        }
    }

    private var titleRow: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if item != nil, showsPersonalDetails {
                TextField("Title", text: $title, prompt: Text("Add a title"))
                    .textFieldStyle(.plain)
                    .font(.title2.weight(.semibold))
                    .focused($titleFocused)
                    .focusEffectDisabled()
                    .onSubmit(saveTitle)
                    .accessibilityIdentifier(AccessibilityID.clipInspectorTitle)
            } else {
                Spacer()
            }
            if let item, let editor, model.snippetDraft == nil {
                PopUpMenuButton(items: ClipWindowActions(
                    item: item, editor: editor, appState: appState,
                    nsfwMode: NSFWMode(rawValue: nsfwModeRaw) ?? .blur, report: model.say
                ).menuItems) {
                    Image(systemName: "ellipsis.circle")
                        .imageScale(.large)
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("More")
                .accessibilityLabel("More")
                .accessibilityIdentifier(AccessibilityID.clipInspectorMore)
            }
        }
    }

    /// The snippet editor in place of the card (ADR 0075); its Cancel and Esc go back to the text as typed.
    private func snippetPane(_ snippet: SnippetEditorDraft) -> some View {
        ScrollView {
            SnippetEditorView(
                draft: snippet, freeShortcutSlot: nil,
                onSave: { edited in Task { await model.commitSnippet(edited) } },
                onCancel: { model.endSnippet() }
            )
            .id(snippet.id)
            .disabled(model.isSaving)
        }
        .frame(maxHeight: .infinity)
    }

    /// Make Snippet for a text clip, Edit as Snippet for one that is already a snippet; nothing for a secret.
    private var snippetTitle: LocalizedStringKey? {
        guard let item, model.isEditable, item.sensitivity == nil else { return nil }
        // The whole text is already in the model; `isTemplate` would open the sealed preview on every draw.
        if item.isPinned, model.original.contains("{{") { return "Edit as Snippet\u{2026}" }
        let open = CardConcealment(screenShareBlur: false, nsfwBlurred: false, maskedSecret: false, secretShown: false)
        return TextEditPolicy.offersMakeSnippet(
            type: item.type, analysisPending: item.analysisPending, isSecret: false, isSnippet: false,
            concealment: open
        ) ? "Make Snippet\u{2026}" : nil
    }

    /// The card's facts as on its hover card, without the collection, which has its own chip.
    private var facts: String? {
        guard let item else { return nil }
        let line = DetailFactsText.facts(
            for: item, collectionName: nil, shownText: item.gridPreview, wasCut: false, isRevealed: model.isEditable
        )
        .filter { if case .collection = $0 { false } else { true } }
        return line.isEmpty ? nil : DetailFactsText.line(line, calendar: calendar, locale: locale)
    }

    /// Saved only when the person changed it, the clip still exists and the history is not locked (the window can
    /// close after a delete or the lock, which has already emptied Undo).
    /// Treat as Secret takes the text out of the window; Not a Secret (after its Touch ID) brings it back (ADR 0003).
    private func followSecrecy(_ isSecret: Bool) {
        if isSecret {
            Task { await model.conceal() }
        } else if let item, !model.isEditable {
            appState.openTextEditor?(item, false)
        }
    }

    private func saveTitle() {
        guard let item, let editor, showsPersonalDetails, !item.isDeleted, item.modelContext != nil,
              !appState.isHistoryLockedNow(), ClipDetailsEdit.personChanged(title, from: titleBaseline) else { return }
        let saved = ClipDetailsEdit.title(title)
        titleBaseline = title
        guard saved != item.customTitle else { return }
        editor.edit(item) { $0.customTitle = saved }
    }

    @ViewBuilder
    private var content: some View {
        if isCovered {
            Label("Hidden while clip contents are covered", systemImage: "eye.slash")
                .pestoCaption()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if !model.isEditable, !showsPreview {
            Label("Hidden on the shelf. Show reveals it.", systemImage: "lock")
                .pestoCaption()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if !model.isEditable {
            if let item { ClipInspectorPreview(item: item) }
        } else {
            TextEditor(text: $model.draft)
                .font(model.isMonospaced ? .body.monospaced() : .body)
                .scrollContentBackground(.hidden)
                .focused($editorFocused)
                .focusEffectDisabled()
                .accessibilityLabel("Clip text")
                .accessibilityIdentifier(AccessibilityID.textEditor)
        }
    }
}
