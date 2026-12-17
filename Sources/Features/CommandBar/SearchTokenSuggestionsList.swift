// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// Autocomplete popover shown below/above the macOS search field while typing an `@` filter token (e.g. `@sensitive`,
/// `@code`, `@today`, `@pinned`, `@red`, `@app:`).
struct SearchTokenSuggestionsList: View {
    let hints: [SearchTokenHint]
    var highlightedIndex: Int = 0
    let onSelect: (SearchTokenHint) -> Void
    @Environment(\.pestoAccent) private var accent
    @State private var hoveredID: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Filters")
                .font(.caption2.weight(.semibold))
                .pestoQuiet()
                .padding(.horizontal, 10)
                .padding(.top, 6)
                .padding(.bottom, 2)

            ForEach(Array(hints.enumerated()), id: \.element.id) { index, hint in
                let isActive = hoveredID == hint.id || (hoveredID == nil && index == highlightedIndex)
                Button {
                    onSelect(hint)
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: hint.symbolName)
                            .font(.caption)
                            .frame(width: 14)
                            .foregroundStyle(isActive ? accent : .primary)
                            .opacity(isActive ? 1 : 0.65)
                        Text(hint.token)
                            .font(.callout.monospaced().weight(.medium))
                        Spacer(minLength: 12)
                        Text(hint.label)
                            .font(.caption)
                            .pestoQuiet()
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(isActive ? accent.opacity(0.14) : Color.clear)
                    )
                    .padding(.horizontal, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { hovering in
                    hoveredID = hovering ? hint.id : (hoveredID == hint.id ? nil : hoveredID)
                }
                .accessibilityLabel(Text("\(hint.token), \(hint.label)"))
                .accessibilityAddTraits(isActive ? .isSelected : [])
            }
        }
        .padding(.bottom, 6)
        .frame(minWidth: 230)
    }
}
