// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// The questions a snippet asks when it is pasted, one row each, and the fills Pesto makes by itself. A row renames,
/// changes and removes its question everywhere it appears in the text.
struct SnippetQuestionRows: View {
    @Binding var text: String
    /// Whether a row's field has the keyboard, so the Clip window counts the questions and the text as one place.
    var onFocus: (Bool) -> Void = { _ in }
    @Environment(\.pestoAccent) private var accent

    var body: some View {
        let questions = FillInParser.fields(in: text)
        let detected = FillInParser.detectedVariables(in: text)
        VStack(alignment: .leading, spacing: 8) {
            if questions.isEmpty, detected.isEmpty {
                Text("Nothing is asked yet. Add a question, and Pesto asks for it when you paste.")
                    .pestoCaption()
            } else {
                ForEach(questions) { question in
                    QuestionRow(question: question, text: $text, onFocus: onFocus)
                }
                if !detected.isEmpty {
                    detectedSection(detected)
                }
            }
            fills
        }
    }

    private func detectedSection(_ detected: [FillInParser.DetectedVariable]) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Detected placeholders in your text").pestoCaption()
                Spacer()
                if detected.count > 1 {
                    Button("Turn All into Questions") {
                        text = FillInParser.convertingAllVariables(in: text)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
            ForEach(detected) { variable in
                HStack(spacing: 8) {
                    Text(verbatim: variable.rawToken)
                        .scaledFont(size: 11.5, design: .monospaced)
                        .foregroundStyle(accent)
                    Spacer(minLength: 4)
                    Button(variable.isFill ? "Use Fill" : "Turn into Question") {
                        text = FillInParser.convertingVariable(variable, in: text)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))
                .overlay {
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [4, 3]))
                        .foregroundStyle(Color.secondary.opacity(0.4))
                }
            }
        }
    }

    @ViewBuilder
    private var fills: some View {
        let used =
            Array(NSOrderedSet(array: FillInParser.highlights(in: text).filter { $0.kind == .fill }.map(\.label)))
            .compactMap { $0 as? String }
        if !used.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                Text("Filled in by Pesto").pestoCaption()
                PlaceholderFlowLayout(spacing: 6) {
                    ForEach(used, id: \.self) { label in
                        Text(verbatim: label)
                            .scaledFont(size: 11, design: .monospaced)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .overlay { Capsule().strokeBorder(style: StrokeStyle(lineWidth: 1, dash: [3, 2])) }
                            .pestoQuiet()
                    }
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Filled in by Pesto when you paste")
        }
    }
}

private struct QuestionRow: View {
    private enum RowField {
        case name, startsWith, options
    }

    let question: SnippetField
    @Binding var text: String
    let onFocus: (Bool) -> Void
    @Environment(\.pestoAccent) private var accent
    @State private var name: String
    @State private var isOpen = false
    @FocusState private var focused: RowField?

    init(question: SnippetField, text: Binding<String>, onFocus: @escaping (Bool) -> Void) {
        self.question = question
        _text = text
        self.onFocus = onFocus
        _name = State(initialValue: question.label)
    }

    private var symbol: String {
        switch question.kind {
        case .text: "character.cursor.ibeam"
        case .choice: "list.bullet"
        case .optional: "switch.2"
        }
    }

    private var kindName: LocalizedStringKey {
        switch question.kind {
        case .text: "Text"
        case .choice: "Choice"
        case .optional: "Optional section"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                Image(systemName: symbol).foregroundStyle(accent).frame(width: 18).accessibilityHidden(true)
                TextField("", text: $name, prompt: Text("Question name"))
                    .labelsHidden()
                    .textFieldStyle(.plain)
                    .scaledFont(size: 12, weight: .semibold)
                    .focused($focused, equals: .name)
                    .onSubmit(commitName)
                    .onChange(of: focused == .name) { _, isName in if !isName { commitName() } }
                    .accessibilityLabel("Question name")
                    .accessibilityIdentifier(AccessibilityID.snippetQuestionName)
                Spacer(minLength: 4)
                if question.kind != .optional {
                    Button {
                        isOpen.toggle()
                    } label: {
                        HStack(spacing: 4) {
                            Text(kindName).pestoCaption()
                            Image(systemName: isOpen ? "chevron.up" : "chevron.down")
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .help("Default value and options")
                    .accessibilityLabel(isOpen ? "Hide details" : "Show details")
                } else {
                    Text(kindName).pestoCaption()
                }
                Button {
                    if let removed = FillInParser.removing(question.label, from: text) { text = removed }
                } label: {
                    Image(systemName: "xmark")
                }
                .buttonStyle(.plain)
                .help("Remove this question")
                .accessibilityLabel("Remove \(question.label)")
            }
            if isOpen { details }
        }
        .padding(8)
        .background(RoundedRectangle(cornerRadius: 8).fill(accent.opacity(0.08)))
        .overlay { RoundedRectangle(cornerRadius: 8).strokeBorder(accent.opacity(0.25)) }
        .onChange(of: question.label) { _, label in name = label }
        .onChange(of: focused != nil) { _, hasFocus in onFocus(hasFocus) }
    }

    @ViewBuilder
    private var details: some View {
        switch question.kind {
        case let .text(multiline):
            TextField("", text: defaultBinding, prompt: Text("Starts with (optional)"))
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .focused($focused, equals: .startsWith)
                .accessibilityLabel("Starts with")
            Toggle("Multiple lines", isOn: Binding(
                get: { multiline },
                set: { change(SnippetField(
                    label: question.label,
                    kind: .text(multiline: $0),
                    defaultValue: question.defaultValue
                )) }
            ))
            .pestoCheckboxToggleStyle()
        case let .choice(options):
            TextField("", text: Binding(
                get: { options.joined(separator: ", ") },
                set: { value in
                    let list = value.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
                        .filter { !$0.isEmpty }
                    guard !list.isEmpty else { return }
                    change(SnippetField(label: question.label, kind: .choice(list), defaultValue: list.first))
                }
            ), prompt: Text("Hi, Hello, Dear"))
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .focused($focused, equals: .options)
                .accessibilityLabel("Options, separated by commas")
        case .optional:
            EmptyView()
        }
    }

    private var defaultBinding: Binding<String> {
        Binding(
            get: { question.defaultValue ?? "" },
            set: { value in
                change(SnippetField(
                    label: question.label,
                    kind: question.kind,
                    defaultValue: value.isEmpty ? nil : value
                ))
            }
        )
    }

    private func change(_ field: SnippetField) {
        if let updated = FillInParser.updating(question.label, to: field, in: text) { text = updated }
    }

    private func commitName() {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard trimmed != question.label else { return }
        if let renamed = FillInParser.renaming(question.label, to: trimmed, in: text) {
            text = renamed
        } else {
            name = question.label
        }
    }
}
