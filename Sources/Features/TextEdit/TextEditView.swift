// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SwiftUI

/// The Clip window's one column (ADR 0016): the title with the ••• menu, the clip drawn as its card, its properties
/// as chips and the note. The text is typed in place and saved when the keyboard leaves it, on ⌘S and when the window
/// closes; there is no Save button. A clip whose text is not editable (a picture, a file, a hidden secret) shows
/// through `ClipInspectorPreview`. A snippet is edited in the same card (ADR 0016): its tokens are highlighted, Insert
/// sits in the foot and its questions under the card; Make Question (the foot's Make Snippet…, the text's menu, ⌥⌘/)
/// turns the selection into one.
struct TextEditView: View {
    @Bindable var model: TextEditModel
    let item: ClipboardItem?
    let editor: ClipEditor?
    var collections: [Pinboard] = []
    var showsPreview = true
    var showsPersonalDetails = true
    var canToggleNSFW = false
    var isNSFWShown = false
    var onToggleNSFW: (() -> Void)?
    var canToggleSecret = false
    var isSecretShown = false
    var onToggleSecret: (() -> Void)?
    @Environment(AppState.self) private var appState
    @Environment(\.calendar) private var calendar
    @Environment(\.locale) private var locale
    @Environment(\.pestoAccent) private var accent
    @AppStorage(Setting.screenSharingPrivacy) private var screenSharingPrivacy: Bool
    @AppStorage(Setting.nsfwMode) private var nsfwModeRaw: String
    @State private var editorFocused = false
    @State private var textHandle = SnippetTextHandle()
    @State private var pendingInsertion: SnippetInsertionRequest?
    @FocusState private var titleFocused: Bool
    @State private var title = ""
    @State private var titleBaseline = ""

    private var textFont: NSFont {
        let size = NSFont.preferredFont(forTextStyle: .body).pointSize
        return model.isMonospaced ? .monospacedSystemFont(ofSize: size, weight: .regular) : .systemFont(ofSize: size)
    }

    private var isCovered: Bool {
        appState.isContentCovered(screenSharingPrivacy: screenSharingPrivacy)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            titleRow
            ClipWindowCard(
                item: item, isFocused: editorFocused && model.isEditable, facts: facts,
                hasAccessory: !isCovered && footAccessory != .none,
                content: { content },
                accessory: { accessory }
            )
            .frame(minHeight: 140)
            .layoutPriority(1)
            if let message = model.message {
                Label(message, systemImage: "exclamationmark.circle")
                    .pestoCaption()
                    .accessibilityIdentifier(AccessibilityID.textEditMessage)
            } else if model.snippetNote == .noLongerSnippet {
                noLongerSnippetNote
            }
            if showsQuestions {
                ClipWindowQuestions(text: $model.draft) { model.focusMoved(questions: $0) }
            }
            if let item, let editor {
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
            .disabled(!model.isEditable || isCovered)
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
        .onChange(of: item?.sensitivityRaw != nil) { _, isSecret in followSecrecy(isSecret) }
        .onChange(of: item?.isPinned) { _, pinned in model.setPinned(pinned == true) }
        .onChange(of: item?.contentHash) { _, stored in followStoredText(stored) }
        .onDisappear(perform: saveTitle)
        .task(id: model.clipID) {
            // Edit Text puts the keyboard in the text; Show Details (⌘I) opens with nothing focused.
            guard model.isEditable, model.focusesText else { return }
            try? await Task.sleep(for: .milliseconds(80))
            textHandle.focus()
        }
    }

    private static let titleLineHeight: CGFloat = {
        let size = NSFont.preferredFont(forTextStyle: .title2).pointSize
        return NSLayoutManager().defaultLineHeight(for: .systemFont(ofSize: size, weight: .semibold))
    }()

    private var titleRow: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            if item != nil, showsPersonalDetails {
                TextField("Title", text: $title, prompt: Text("Add a title"))
                    .textFieldStyle(.plain)
                    .font(.title2.weight(.semibold))
                    // Measured before its font is set, the field asks for the height of body text and cuts the title.
                    .frame(height: Self.titleLineHeight, alignment: .top)
                    .focused($titleFocused)
                    .focusEffectDisabled()
                    .onSubmit(saveTitle)
                    .accessibilityIdentifier(AccessibilityID.clipInspectorTitle)
            } else {
                Spacer()
            }
            let showsCenteredRevealCTA = !isCovered && !model.isEditable && !showsPreview
            if canToggleSecret, let onToggleSecret, isSecretShown || !showsCenteredRevealCTA {
                Button(
                    isSecretShown ? "Hide" : "Show",
                    systemImage: isSecretShown ? "eye.slash" : "eye",
                    action: onToggleSecret
                )
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityLabel(isSecretShown ? "Hide secret clip" : "Show secret clip")
            }
            if canToggleNSFW, !canToggleSecret || isSecretShown, let onToggleNSFW,
               isNSFWShown || !showsCenteredRevealCTA
            {
                Button(
                    isNSFWShown ? "Hide" : "Show",
                    systemImage: isNSFWShown ? "eye.slash" : "eye",
                    action: onToggleNSFW
                )
                .buttonStyle(.bordered)
                .controlSize(.small)
                .accessibilityLabel(isNSFWShown ? "Hide sensitive clip" : "Show sensitive clip")
            }
            if let item, let editor {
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

    private enum FootAccessory {
        case none, makeSnippet, insert
    }

    /// Insert for a snippet; Make Snippet… for a text clip that may become one; nothing for a secret.
    private var footAccessory: FootAccessory {
        guard let item, model.isEditable, item.sensitivity == nil else { return .none }
        // The whole text is already in the model; `isTemplate` would open the sealed preview on every draw.
        if model.isSnippet { return .insert }
        let open = CardConcealment(screenShareBlur: false, nsfwBlurred: false, maskedSecret: false, secretShown: false)
        return TextEditPolicy.offersMakeSnippet(
            type: item.type, analysisPending: item.analysisPending, isSecret: false, isSnippet: false,
            concealment: open
        ) ? .makeSnippet : .none
    }

    @ViewBuilder
    private var accessory: some View {
        switch footAccessory {
        case .none:
            EmptyView()
        case .makeSnippet:
            Button("Make Snippet\u{2026}") { makeQuestion(at: textHandle.selectedRange) }
                .buttonStyle(.pestoLink)
                .font(.caption)
                .disabled(model.isNamingQuestion || model.isSaving)
                .help("Turn selected words into a question, or insert one at the cursor")
                .accessibilityIdentifier(AccessibilityID.clipInspectorMakeSnippet)
        case .insert:
            SnippetFieldMenu(
                insert: { pendingInsertion = SnippetInsertionRequest(token: $0) }, inCardFoot: true,
                makeQuestion: { makeQuestion(at: textHandle.selectedRange) }
            )
        }
    }

    private var showsQuestions: Bool {
        model.isEditable && model.isPinned && !isCovered && SnippetEditPolicy.showsQuestions(model.draft)
    }

    private var noLongerSnippetNote: some View {
        HStack(spacing: 6) {
            Text("No longer a snippet").pestoCaption()
            Button("Undo") { appState.performUndo() }
                .buttonStyle(.pestoLink)
                .font(.caption)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(AccessibilityID.snippetNote)
    }

    private func makeQuestion(at selection: NSRange) {
        let fallback = String(localized: "question", comment: "The name of a question made from selected text")
        // A selection that touches a question makes none.
        let possible = SnippetEditPolicy.makingQuestion(in: model.draft, selection: selection, fallbackName: fallback)
        guard possible != nil else {
            NSSound.beep()
            return
        }
        Task {
            let made = await model.makeQuestion(selection: selection, title: title, fallbackName: fallback)
            guard let name = made else { return }
            textHandle.show(model.draft, selecting: name)
        }
    }

    /// The stored text changed under the window (Undo, sync) while nothing is typed here: show it.
    private func followStoredText(_ stored: String?) {
        guard let item, let stored, stored != model.revision, model.isEditable, !model.hasUnsavedChanges,
              !model.isSaving,
              item.sensitivityRaw == nil || isSecretShown, let text = item.blob?.decryptedText() else { return }
        model.load(
            clipID: item.id, text: text, revision: stored, isMonospaced: model.isMonospaced, isEditable: true,
            isPinned: item.isPinned
        )
    }

    /// The card's facts as on its hover card, without the collection, which has its own chip.
    private var facts: String? {
        guard let item else { return nil }
        let revealed = item.sensitivityRaw == nil ? model.isEditable : isSecretShown
        let liveDraft = model.isEditable && revealed ? model.draft : nil
        let line = DetailFactsText.facts(
            for: item, collectionName: nil, shownText: liveDraft ?? item.gridPreview, wasCut: false,
            isRevealed: revealed, characterCountOverride: liveDraft?.count
        )
        .filter { if case .collection = $0 { false } else { true } }
        return line.isEmpty ? nil : DetailFactsText.line(line, calendar: calendar, locale: locale)
    }

    /// Saved only when the person changed it, the clip still exists and the history is not locked (the window can
    /// close after a delete or the lock, which has already emptied Undo).
    /// Treat as Secret takes the text out of the window; Not a Secret (after its Touch ID) brings it back (ADR 0003).
    private func followSecrecy(_ isSecret: Bool) {
        if isSecret {
            if let item { appState.revealedSecretIDs.remove(item.id) }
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
            VStack(spacing: 10) {
                Label("Hidden clip. Show reveals it.", systemImage: "lock")
                    .pestoCaption()
                if canToggleSecret, !isSecretShown, let onToggleSecret {
                    Button("Show", systemImage: "eye", action: onToggleSecret)
                        .buttonStyle(.pestoProminent)
                        .controlSize(.small)
                        .accessibilityLabel("Show secret clip")
                } else if canToggleNSFW, !isNSFWShown, let onToggleNSFW {
                    Button("Show", systemImage: "eye", action: onToggleNSFW)
                        .buttonStyle(.pestoProminent)
                        .controlSize(.small)
                        .accessibilityLabel("Show sensitive clip")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if !model.isEditable {
            if let item { ClipInspectorPreview(item: item) }
        } else {
            SnippetBodyEditor(
                text: $model.draft, pendingInsertion: $pendingInsertion, focusOnAppear: false,
                accent: NSColor(accent), font: textFont, highlights: model.isPinned,
                identifier: AccessibilityID.textEditor, handle: textHandle,
                onFocus: { focused in
                    editorFocused = focused
                    model.focusMoved(text: focused)
                },
                makeQuestion: { makeQuestion(at: $0) }
            )
            .accessibilityLabel("Clip text")
        }
    }
}
