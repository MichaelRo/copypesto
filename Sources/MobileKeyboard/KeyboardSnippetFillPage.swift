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
    @State private var layoutIndex = 0
    @Environment(\.pestoAccent) private var accent
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    private var layouts: [SearchKeyboardLayout] {
        KeyboardLetters.resolvedLayouts()
    }

    var body: some View {
        if plan.fields.indices.contains(fieldIndex) {
            let field = plan.fields[fieldIndex]
            let answerAnchor: UnitPoint? = if case .text = field.kind { .bottom } else { nil }
            VStack(spacing: 6) {
                HStack {
                    Button("Cancel", action: cancel)
                    if fieldIndex > 0 {
                        Button("Back") { move(from: field, by: -1) }
                    }
                    Spacer()
                    Button(fieldIndex == plan.fields.count - 1 ? "Insert" : "Next") {
                        move(from: field, by: 1)
                    }
                    .fontWeight(.semibold)
                }
                Text(field.label)
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityAddTraits(.isHeader)
                ScrollView {
                    responses(to: field)
                }
                .defaultScrollAnchor(answerAnchor, for: .initialOffset)
                .defaultScrollAnchor(answerAnchor, for: .sizeChanges)
                .id(field.id)
                if case let .text(multiline) = field.kind, !layouts.isEmpty {
                    let layout = layouts[layoutIndex % layouts.count]
                    KeyboardLetters(model: input, layout: digits ? .digits : .letters(layout))
                    inputKeys(multiline: multiline, layout: layout)
                }
            }
            .padding(.horizontal, 3)
            .onAppear {
                guard input.searchQuery == nil else { return }
                fills = .initial(for: plan.fields, remembered: entry.fieldMemory ?? [:])
                open(field)
            }
        }
    }

    private func inputKeys(multiline: Bool, layout: SearchKeyboardLayout) -> some View {
        HStack(spacing: 6) {
            Button {
                digits.toggle()
            } label: {
                Text(digits ? "ABC" : "123")
                    .frame(minWidth: 44, minHeight: 34)
            }
            .buttonStyle(KeyboardKeyStyle(isFunction: true))
            if layouts.count > 1 {
                Button {
                    layoutIndex = (layoutIndex + 1) % layouts.count
                    digits = false
                } label: {
                    Text(verbatim: layout.shortName)
                        .frame(minWidth: 44, minHeight: 34)
                }
                .buttonStyle(KeyboardKeyStyle(isFunction: true))
                .accessibilityLabel(Text("Change Keyboard Language"))
            }
            Button {
                input.typeInSearch(" ")
            } label: {
                Text("Space")
                    .frame(maxWidth: .infinity, minHeight: 34)
            }
            .buttonStyle(KeyboardKeyStyle())
            if multiline {
                Button {
                    input.typeInSearch("\n")
                } label: {
                    Image(systemName: "return")
                        .frame(minWidth: 44, minHeight: 34)
                }
                .buttonStyle(KeyboardKeyStyle(isFunction: true))
                .accessibilityLabel(Text("New Line"))
            }
        }
    }

    @ViewBuilder
    private func responses(to field: SnippetField) -> some View {
        switch field.kind {
        case .text:
            let answer = input.searchQuery?.text ?? ""
            Text(formattedAnswer(answer))
                .frame(maxWidth: .infinity, minHeight: 34, alignment: .leading)
                .padding(.horizontal, 9)
                .background(
                    KeyboardChrome.fieldFill(dark: colorScheme == .dark, reduceTransparency: reduceTransparency),
                    in: RoundedRectangle(cornerRadius: 8)
                )
                .overlay {
                    RoundedRectangle(cornerRadius: 8)
                        .strokeBorder(KeyboardChrome.fieldBorder(accent: accent, dark: colorScheme == .dark))
                        .allowsHitTesting(false)
                }
                .environment(
                    \.layoutDirection,
                    !layouts.isEmpty && layouts[layoutIndex % layouts.count].isRTL ? .rightToLeft : .leftToRight
                )
                .accessibilityLabel(field.label)
                .accessibilityValue(Text(verbatim: answer))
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

    private func formattedAnswer(_ answer: String) -> AttributedString {
        var caret = AttributedString("▏")
        caret.foregroundColor = accent
        return AttributedString(answer) + caret
    }

    private func move(from field: SnippetField, by offset: Int) {
        if case .text = field.kind { fills.values[field.id] = input.searchQuery?.text ?? "" }
        let next = fieldIndex + offset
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
