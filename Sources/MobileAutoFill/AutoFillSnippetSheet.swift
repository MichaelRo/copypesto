// SPDX-License-Identifier: MIT
import PestoExtensionCore
import PestoMobileUI
import SwiftUI

struct PendingAutoFillSnippet: Identifiable {
    let entry: QuickInsertEntry
    let plan: SnippetCopyPlan
    var id: UUID {
        entry.id
    }
}

struct AutoFillSnippetSheet: View {
    let fill: PendingAutoFillSnippet
    let onInsert: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var fills: SnippetFills
    @FocusState private var focusedFieldID: String?

    init(fill: PendingAutoFillSnippet, onInsert: @escaping (String) -> Void) {
        self.fill = fill
        self.onInsert = onInsert
        _fills = State(initialValue: SnippetFills.initial(
            for: fill.plan.fields,
            remembered: fill.entry.fieldMemory ?? [:]
        ))
    }

    private var textFieldIDs: [String] {
        fill.plan.fields.compactMap {
            if case .text = $0.kind { return $0.id }
            return nil
        }
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(fill.plan.fields) { field in
                        switch field.kind {
                        case let .text(multiline):
                            VStack(alignment: .leading, spacing: 4) {
                                Text(field.label)
                                    .font(.caption)
                                    .pestoQuiet()
                                    .accessibilityHidden(true)
                                TextField(
                                    field.defaultValue ?? field.label,
                                    text: Binding(
                                        get: { fills.values[field.id] ?? "" },
                                        set: { fills.values[field.id] = $0 }
                                    ),
                                    axis: multiline ? .vertical : .horizontal
                                )
                                .lineLimit(multiline ? 1...6 : 1...1)
                                .accessibilityLabel(field.label)
                                .focused($focusedFieldID, equals: field.id)
                                .submitLabel(multiline ? .return : .done)
                                .onSubmit {
                                    guard !multiline else { return }
                                    insertExpanded()
                                }
                            }
                        case let .choice(choices):
                            Picker(field.label, selection: Binding(
                                get: { fills.values[field.id] ?? choices.first ?? "" },
                                set: { fills.values[field.id] = $0 }
                            )) {
                                ForEach(choices, id: \.self) { choice in
                                    Text(choice).tag(choice)
                                }
                            }
                        case .optional:
                            Toggle(field.label, isOn: Binding(
                                get: { fills.included.contains(field.id) },
                                set: { included in
                                    if included {
                                        fills.included.insert(field.id)
                                    } else {
                                        fills.included.remove(field.id)
                                    }
                                }
                            ))
                        }
                    }
                }
            }
            .onAppear {
                focusedFieldID = textFieldIDs.first
            }
            .navigationTitle(fill.entry.label())
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Insert", action: insertExpanded)
                        .keyboardShortcut(.return, modifiers: .command)
                }
            }
        }
    }

    private func insertExpanded() {
        let expanded = fill.plan.expanded(
            fill.entry.text, fills: fills, pastedClipboard: "", at: .now
        )
        onInsert(expanded)
    }
}
