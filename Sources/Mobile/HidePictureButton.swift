// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// Hides a shown secret picture again: the picture is dropped from the card as it hides.
struct HidePictureButton: View {
    let id: UUID
    @Environment(MobileAppState.self) private var appState

    var body: some View {
        Button("Hide", systemImage: "eye.slash") { appState.secretReveal.hide(id) }
            .labelStyle(.iconOnly)
            .foregroundStyle(.primary)
            .frame(width: 44, height: 44)
            .contentShape(.rect)
    }
}
