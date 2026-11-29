// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

struct KeyboardPendingSnippet {
    let entry: QuickInsertEntry
    let plan: SnippetCopyPlan
    let longPress: Bool
    let wordToReplace: KeyboardWord.Query?
    let documentID: UUID?
}

struct KeyboardSnippetFillPage: View {
    let entry: QuickInsertEntry
    let plan: SnippetCopyPlan
    let cancel: () -> Void
    let insert: (SnippetFills) -> Void

    @State private var fills = SnippetFills()
    @State private var input = KeyboardModel()
    @State private var fieldIndex = 0
    @State private var digits = false

    var body: some View {
        if plan.fields.indices.contains(fieldIndex) {
            let field = plan.fields[fieldIndex]
            VStack(spacing: 6) {
                HStack {
                    Button("Cancel", action: cancel)
                    Spacer()
                    Text(field.label).font(.subheadline.bold()).lineLimit(1)
                    Spacer()
                    Button(fieldIndex == plan.fields.count - 1 ? "Insert" : "Next") { accept(field) }
                }
                ScrollView {
                    responses(to: field)
                }
                if case .text = field.kind {
                    if let layout = KeyboardLetters.resolvedLayouts().first {
                        KeyboardLetters(model: input, layout: digits ? .digits : .letters(layout))
                    }
                    HStack {
                        Button(digits ? "ABC" : "123") { digits.toggle() }
                        Button("Space") { input.typeInSearch(" ") }
                            .frame(maxWidth: .infinity)
                        if case .text(multiline: true) = field.kind {
                            Button("New Line") { input.typeInSearch("\n") }
                        }
                    }
                    .buttonStyle(.bordered)
                }
            }
            .onAppear {
                fills = .initial(for: plan.fields, remembered: entry.fieldMemory ?? [:])
                open(field)
            }
        }
    }

    @ViewBuilder
    private func responses(to field: SnippetField) -> some View {
        switch field.kind {
        case .text:
            Text(input.searchQuery?.text ?? "")
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityLabel(field.label)
        case let .choice(choices):
            ForEach(choices, id: \.self) { choice in
                Button {
                    fills.values[field.id] = choice
                } label: {
                    Label(choice, systemImage: fills.values[field.id] == choice ? "checkmark.circle.fill" : "circle")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        case .optional:
            Toggle(field.label, isOn: Binding(
                get: { fills.included.contains(field.id) },
                set: { if $0 { fills.included.insert(field.id) } else { fills.included.remove(field.id) } }
            ))
        }
    }

    private func accept(_ field: SnippetField) {
        if case .text = field.kind { fills.values[field.id] = input.searchQuery?.text ?? "" }
        let next = fieldIndex + 1
        if plan.fields.indices.contains(next) {
            fieldIndex = next
            open(plan.fields[next])
        } else {
            insert(fills)
        }
    }

    private func open(_ field: SnippetField) {
        input.openSearch(starting: fills.values[field.id], limit: QuickInsertPolicy.maxEntryBytes)
        digits = false
    }
}
