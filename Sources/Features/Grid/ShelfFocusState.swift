// SPDX-License-Identifier: MIT
import Observation
import PestoCore
import SwiftUI

/// Isolates keyboard focus index and keyboard-revealed detail ID from `GridView.body` so arrow-key navigation
/// only updates the two cards whose focus actually changed instead of re-evaluating the whole shelf row (P1-3).
@MainActor
@Observable
final class ShelfFocusState {
    var index = 0
    var revealedID: UUID?
    /// Stored outside `@State` and `@Observable` so arrow-key focus changes never mark `GridView.body` dirty (P1-3).
    @ObservationIgnored var focusedID: UUID?
}

/// Zero-size sibling observing `ShelfFocusState.index` so `GridView.body` never subscribes to focus changes.
struct ShelfFocusObserverView: View {
    let focusState: ShelfFocusState
    let onFocusIndexChanged: (Int) -> Void

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
            .onChange(of: focusState.index) { _, idx in
                onFocusIndexChanged(idx)
            }
    }
}

/// Isolates per-card focus observation so arrow-key navigation updates only cards whose focus/detail state changed
/// without re-evaluating `GridView.body` (P1-3).
struct FocusBoundCard<Content: View>: View {
    let focusState: ShelfFocusState
    let index: Int
    let itemID: UUID
    @ViewBuilder let content: (_ isFocused: Bool, _ revealsDetail: Bool) -> Content

    var body: some View {
        let isFocused = focusState.index == index
        let revealsDetail = DetailPopoverPolicy.keyboardReveals(itemID: itemID, revealedID: focusState.revealedID)
        content(isFocused, revealsDetail)
    }
}
