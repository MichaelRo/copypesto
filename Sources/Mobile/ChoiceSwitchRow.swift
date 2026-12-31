// SPDX-License-Identifier: MIT
import SwiftUI

/// A setting with two short choices, both in view. A switch, not a menu: iOS 27 adds Ask Siri to every menu and offers
/// no way to leave it out. A segmented control keeps its small text, so the largest sizes get a list with a checkmark.
struct ChoiceSwitchRow<Choice: Hashable>: View {
    let title: LocalizedStringKey
    @Binding var selection: Choice
    let choices: [(value: Choice, label: LocalizedStringKey)]
    let identifier: String
    var caption: LocalizedStringKey?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        if typeSize.isAccessibilitySize {
            picker.pickerStyle(.inline)
            captionText
        } else {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 12) {
                    Text(title).frame(maxWidth: .infinity, alignment: .leading)
                    picker.pickerStyle(.segmented).labelsHidden().fixedSize()
                }
                captionText
            }
        }
    }

    @ViewBuilder
    private var captionText: some View {
        if let caption {
            Text(caption)
                .font(.footnote)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var picker: some View {
        Picker(title, selection: $selection) {
            ForEach(choices, id: \.value) { Text($0.label).tag($0.value) }
        }
        .accessibilityIdentifier(identifier)
    }
}
