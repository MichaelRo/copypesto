// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// How a card shows a clip's color mark: a tab, a tint or both (ADR 0095).
struct MarkStylePicker: View {
    let accent: Color
    @AppStorage(Setting.markStyle) private var markStyleRaw: String

    var body: some View {
        Picker("Mark style", selection: $markStyleRaw) {
            ForEach(MarkStyleChoice.allCases, id: \.rawValue) { choice in
                Text(choice.title).tag(choice.rawValue)
            }
        }
        .tint(accent)
    }
}
