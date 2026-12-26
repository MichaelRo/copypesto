// SPDX-License-Identifier: MIT
import AppKit
import SwiftUI

/// A card's title, which a click renames while the card has focus. It is one button in both states: swapping between a
/// button and plain text made SwiftUI fade a second title in at the card's lifted place.
struct RenameableTitle<Content: View>: View {
    let isActive: Bool
    let rename: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        Button {
            guard isActive,
                  NSEvent.modifierFlags.isDisjoint(with: [.command, .shift, .option, .control]) else { return }
            rename()
        } label: {
            content()
        }
        .buttonStyle(.plain)
        .help(isActive ? Text("Rename") : Text(verbatim: ""))
        .allowsHitTesting(isActive)
        .focusable(isActive)
    }
}
