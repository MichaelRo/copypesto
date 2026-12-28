// SPDX-License-Identifier: MIT
import SwiftUI

/// A shortcut such as "⇧⌘V" drawn as one small key per symbol.
struct ShortcutKeycaps: View {
    let label: String
    /// The keys in words. VoiceOver reads the symbols by their drawing names.
    let spoken: String

    var body: some View {
        let symbols = Array(label.enumerated())
        HStack(spacing: 4) {
            ForEach(symbols, id: \.offset) { index, symbol in
                if index == 0 {
                    Keycap(symbol: String(symbol))
                        .accessibilityLabel(spoken)
                } else {
                    Keycap(symbol: String(symbol))
                        .accessibilityHidden(true)
                }
            }
        }
    }
}
