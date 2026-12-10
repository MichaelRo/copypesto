// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// The kinds of question Insert ▾ offers, each asked for in `AddQuestionSheet`.
enum SnippetQuestionKind: String, CaseIterable, Identifiable {
    case text = "Text Field"
    case multiline = "Multi-Line Field"
    case choice = "Choice\u{2026}"
    case optional = "Optional Section"

    var id: String {
        rawValue
    }
}

/// Insert ▾ under a snippet's text (ADR 0120): Make Question on the selection, a question of a kind, or an automatic
/// fill, each put in at the caret. The same menu sits under a snippet's card and in New Snippet.
struct SnippetInsertMenu: View {
    /// Puts a token in at the caret, replacing the selection.
    let insert: (String) -> Void
    /// Make Question on the selection; nil leaves it out.
    var makeQuestion: (() -> Void)?

    @State private var pendingKind: SnippetQuestionKind?

    var body: some View {
        Menu {
            if let makeQuestion {
                Button("Make Question from Selection", systemImage: "questionmark.bubble", action: makeQuestion)
                    .accessibilityIdentifier(MobileAccessibilityID.makeQuestionButton)
                Divider()
            }
            ForEach(SnippetQuestionKind.allCases) { kind in
                Button(String(localized: String.LocalizationValue(kind.rawValue))) { pendingKind = kind }
            }
            Menu("Automatic Fill", systemImage: "wand.and.stars") {
                ForEach(MobileSnippetPlaceholders.automaticFills, id: \.token) { placeholder in
                    Button {
                        insert(placeholder.token)
                    } label: {
                        let meaning = String(localized: String.LocalizationValue(placeholder.meaning))
                        Text("\(placeholder.token)  \(meaning)")
                    }
                }
            }
            .accessibilityIdentifier(MobileAccessibilityID.snippetAutomaticFillMenu)
        } label: {
            Label("Insert", systemImage: "plus.bubble")
                .font(.subheadline)
        }
        .accessibilityIdentifier(MobileAccessibilityID.snippetInsertMenu)
        .sheet(item: $pendingKind) { kind in
            AddQuestionSheet(kind: kind, onInsert: insert)
                .presentationDetents([.medium])
        }
    }
}

/// Names a question of one kind (and its starting value or choices) before Insert ▾ puts it in.
struct AddQuestionSheet: View {
    let kind: SnippetQuestionKind
    let onInsert: (String) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var label = ""
    @State private var detail = ""
    @FocusState private var focusesName: Bool

    private var detailTitle: LocalizedStringKey? {
        switch kind {
        case .text, .multiline: "Starts with (optional)"
        case .choice: "Choices, separated by commas"
        case .optional: nil
        }
    }

    private var detailPrompt: String {
        kind == .choice ? "Hi, Hello, Dear" : "Leave empty to ask blank"
    }

    private var field: SnippetField? {
        let name = label.trimmingCharacters(in: .whitespaces)
        let extra = detail.trimmingCharacters(in: .whitespaces)
        let built = switch kind {
        case .text:
            SnippetField(label: name, kind: .text(multiline: false), defaultValue: extra.isEmpty ? nil : extra)
        case .multiline:
            SnippetField(label: name, kind: .text(multiline: true), defaultValue: extra.isEmpty ? nil : extra)
        case .choice:
            SnippetField(
                label: name,
                kind: .choice(
                    extra.split(separator: ",")
                        .map { $0.trimmingCharacters(in: .whitespaces) }
                        .filter { !$0.isEmpty }
                ),
                defaultValue: nil
            )
        case .optional:
            SnippetField(label: name, kind: .optional, defaultValue: nil)
        }
        guard FillInParser.fields(in: built.insertion).first?.label == name else { return nil }
        return built
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Question name") {
                    TextField("Customer name", text: $label)
                        .focused($focusesName)
                }
                if let detailTitle {
                    Section(detailTitle) {
                        TextField(detailPrompt, text: $detail)
                    }
                }
            }
            .navigationTitle(String(localized: String.LocalizationValue(kind.rawValue)))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Insert") {
                        guard let field else { return }
                        onInsert(field.insertion)
                        dismiss()
                    }
                    .bold()
                    .disabled(field == nil)
                }
            }
            .onAppear { focusesName = true }
        }
    }
}
