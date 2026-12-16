// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// New Snippet (ADR 0120), the one snippet editor with a sheet of its own because there is no clip yet: a title, the
/// text with its questions drawn as they are typed and Insert ▾ under it, then "When you copy" and the starters. An
/// existing snippet is edited in its own card in the detail.
struct MobileSnippetEditorView: View {
    let target: LibraryModel.SnippetEditorTarget

    @Environment(MobileAppState.self) private var appState
    @Environment(\.dismiss) private var dismiss

    @State private var title = ""
    @State private var text: String
    @State private var textHandle = ClipTextHandle()
    @State private var showsPlaceholderReference = false
    @State private var isSaving = false
    @State private var isMakingQuestion = false
    @State private var isConfirmingDiscard = false
    @FocusState private var titleFocused: Bool

    init(target: LibraryModel.SnippetEditorTarget) {
        self.target = target
        _text = State(initialValue: target.initialText)
    }

    private var hasChanges: Bool {
        !title.isEmpty || text != target.initialText
    }

    private var canSave: Bool {
        !isSaving && MobileSnippetPlaceholders.canSave(text: text)
    }

    private var isEmptyTemplate: Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var needsPlaceholderHint: Bool {
        SnippetDraft.evaluate(text) == .needsPlaceholder && FillInParser.detectedVariables(in: text).isEmpty
    }

    var body: some View {
        NavigationStack {
            Group {
                if appState.secretReveal.isContentCovered {
                    ContentUnavailableView(
                        "Clip hidden",
                        systemImage: "eye.slash",
                        description: Text("Hide contents is on.")
                    )
                } else {
                    editorForm
                }
            }
            .navigationTitle("New Snippet")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", action: cancel)
                }
                if !appState.secretReveal.isContentCovered {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Add Snippet") { save() }
                            .bold()
                            .keyboardShortcut("s", modifiers: .command)
                            .disabled(!canSave)
                            .accessibilityIdentifier(MobileAccessibilityID.snippetSaveButton)
                    }
                }
            }
        }
        .accessibilityIdentifier(MobileAccessibilityID.snippetEditor)
        .interactiveDismissDisabled(hasChanges)
    }

    private var editorForm: some View {
        Form {
            Section {
                TextField("Title", text: $title, prompt: Text("Thank-you reply"))
                    .font(.title3.weight(.semibold))
                    .focused($titleFocused)
                    .accessibilityIdentifier(MobileAccessibilityID.snippetTitleField)
            }
            Section {
                ClipTextView(
                    text: $text, highlights: true, identifier: MobileAccessibilityID.snippetBodyEditor,
                    handle: textHandle, makeQuestion: { range in makeQuestion(at: range) }
                )
                .frame(minHeight: 136, alignment: .top)
                .overlay(alignment: .topLeading) {
                    if text.isEmpty {
                        Text("Snippet text with {{placeholders}}")
                            .font(.body)
                            .foregroundStyle(.tertiary)
                            .padding(.top, 8)
                            .padding(.leading, 5)
                            .allowsHitTesting(false)
                    }
                }
                .padding(ClipTextView.touchOutset)
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 10) {
                        SnippetInsertMenu(
                            insert: insert,
                            makeQuestion: { makeQuestion(at: textHandle.selection(in: text)) }
                        )
                        .disabled(isMakingQuestion)
                        Menu {
                            ForEach(SnippetStarters.all) { starter in
                                Button(starter.name) { applyStarter(starter) }
                            }
                        } label: {
                            Label("Starters", systemImage: "sparkles")
                                .font(.subheadline.weight(.medium))
                                .lineLimit(1)
                        }
                        Button {
                            showsPlaceholderReference = true
                        } label: {
                            Label("Placeholders", systemImage: "curlybraces")
                                .font(.subheadline.weight(.medium))
                                .lineLimit(1)
                        }
                    }
                    .fixedSize(horizontal: true, vertical: false)
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .buttonBorderShape(.capsule)
                }
            } footer: {
                if isEmptyTemplate {
                    Text(
                        "Type {{date}} for an automatic fill or {{name}} for a fill-in question, " +
                            "or select words and choose Make Question."
                    )
                } else if needsPlaceholderHint {
                    Text("Add a question or a fill, like {{date}}, so Pesto can fill it in when you copy.")
                }
            }
            if SnippetEditPolicy.showsQuestions(text) || !FillInParser.detectedVariables(in: text).isEmpty {
                Section("When you copy") {
                    MobileSnippetQuestionList(text: $text)
                }
            }
            if let notice = appState.notice, notice.isProblem {
                Section {
                    Label(notice.text, systemImage: "exclamationmark.circle")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .onAppear {
            if text.isEmpty { titleFocused = true }
        }
        .confirmationDialog(
            "Discard changes?",
            isPresented: $isConfirmingDiscard,
            titleVisibility: .visible
        ) {
            Button("Discard", role: .destructive) { dismiss() }
            Button("Keep Editing", role: .cancel) {}
        }
        .sheet(isPresented: $showsPlaceholderReference) {
            PlaceholderReferenceSheet { token in
                insert(token)
            }
            .presentationDetents([.medium, .large])
        }
    }

    private struct PlaceholderReferenceSheet: View {
        let onInsert: (String) -> Void

        @Environment(\.dismiss) private var dismiss
        @Environment(\.dynamicTypeSize) private var typeSize

        private static let questionExamples: [(token: String, meaning: String)] = [
            ("{{input:Name}}", "Ask for a short value"),
            ("{{input:Note multiline}}", "Ask for multi-line text"),
            ("{{choice:Tone options=\"Hi|Hello\"}}", "Pick from a list"),
            ("{{optional:Note}}\u{2026}{{/optional}}", "Include an optional section")
        ]

        var body: some View {
            NavigationStack {
                List {
                    Section {
                        ForEach(MobileSnippetPlaceholders.automaticFills, id: \.token) { placeholder in
                            row(token: placeholder.token, meaning: placeholder.meaning, stackVertically: false)
                        }
                    } header: {
                        Text("Automatic fills")
                    } footer: {
                        Text("Choose any placeholder to insert it at the cursor.")
                    }

                    Section {
                        ForEach(Self.questionExamples, id: \.token) { example in
                            row(token: example.token, meaning: example.meaning, stackVertically: true)
                        }
                    } header: {
                        Text("Fill-in questions")
                    } footer: {
                        Text("You can also write {{Name}} and Pesto turns it into a question when you save.")
                    }
                }
                .navigationTitle("Placeholders")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
            }
        }

        private func row(token: String, meaning: String, stackVertically: Bool) -> some View {
            let localizedMeaning = String(localized: String.LocalizationValue(meaning))
            return Button {
                onInsert(token)
                dismiss()
            } label: {
                if stackVertically || typeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: token)
                            .font(.callout.monospaced())
                            .foregroundStyle(.primary)
                            .environment(\.layoutDirection, .leftToRight)
                        Text(localizedMeaning)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    HStack(spacing: 12) {
                        Text(verbatim: token)
                            .font(.callout.monospaced())
                            .foregroundStyle(.primary)
                            .environment(\.layoutDirection, .leftToRight)
                        Spacer(minLength: 8)
                        Text(localizedMeaning)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.trailing)
                    }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(localizedMeaning), \(token)")
            .accessibilityHint(String(localized: "Inserts this placeholder at the cursor"))
        }
    }
}

private extension MobileSnippetEditorView {
    func insert(_ token: String) {
        let step = SnippetDraft.inserting(token, into: text, at: textHandle.selection(in: text))
        text = step.text
        textHandle.select(NSRange(location: step.cursorLocation, length: 0), whenShowing: step.text)
    }

    func makeQuestion(at selection: NSRange) {
        guard !isMakingQuestion else { return }
        let asked = text
        let fallback = String(localized: "question", comment: "The name of a question made from selected text")
        guard SnippetEditPolicy.makingQuestion(in: asked, selection: selection, fallbackName: fallback) != nil else {
            appState.tell(String(localized: "Select text outside a question to make one."), isProblem: true)
            return
        }
        isMakingQuestion = true
        Task {
            defer { isMakingQuestion = false }
            let name = await appState.nameQuestion(in: asked, selection: selection)
            guard text == asked, let made = SnippetEditPolicy.makingQuestion(
                in: asked, selection: selection, name: name, fallbackName: fallback
            ) else { return }
            text = made.text
            textHandle.select(made.nameRange, whenShowing: made.text)
        }
    }

    func applyStarter(_ starter: SnippetStarter) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || SnippetStarters.all.contains(where: { $0.name == trimmed }) {
            title = starter.name
        }
        text = starter.text
        textHandle.select(NSRange(location: (text as NSString).length, length: 0), whenShowing: text)
    }

    func cancel() {
        if hasChanges {
            isConfirmingDiscard = true
        } else {
            dismiss()
        }
    }

    func save() {
        guard let prepared = MobileSnippetPlaceholders.preparedTextForSave(text) else { return }
        isSaving = true
        let draftTitle = title
        Task {
            let saved = await appState.createSnippet(title: draftTitle, text: prepared)
            isSaving = false
            if saved { dismiss() }
        }
    }
}
