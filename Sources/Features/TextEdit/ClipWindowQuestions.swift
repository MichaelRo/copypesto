// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// What a snippet asks when it is pasted, under its card in the Clip window (ADR 0119). Shown only while the text asks
/// or fills in something; its rows edit the text, which saves with it when the keyboard leaves both.
struct ClipWindowQuestions: View {
    @Binding var text: String
    let onFocus: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("When you paste")
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            SnippetQuestionRows(text: $text, onFocus: onFocus)
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier(AccessibilityID.clipWindowQuestions)
    }
}
