// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// Autocomplete popover shown below/above the macOS search field while typing an `@` filter token (e.g. `@sensitive`,
/// `@code`, `@today`, `@pinned`, `@red`, `@app:`).
struct SearchTokenSuggestionsList: View {
    let hints: [SearchTokenHint]
    let onSelect: (SearchTokenHint) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Filters")
                .font(.caption2.weight(.semibold))
                .pestoQuiet()
                .padding(.horizontal, 10)
                .padding(.top, 6)
                .padding(.bottom, 2)

            ForEach(hints) { hint in
                Button {
                    onSelect(hint)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: hint.symbolName)
                            .font(.caption)
                            .frame(width: 14)
                            .pestoQuiet()
                        Text(hint.token)
                            .font(.callout.monospaced().weight(.medium))
                        Spacer(minLength: 12)
                        Text(hint.label)
                            .font(.caption)
                            .pestoQuiet()
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(Text("\(hint.token), \(hint.label)"))
            }
        }
        .padding(.bottom, 6)
        .frame(minWidth: 230)
    }
}
