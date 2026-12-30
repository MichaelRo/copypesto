// SPDX-License-Identifier: MIT
import SwiftUI

extension View {
    /// Says that this part of Settings has a sheet or a question open, so another question waits for its end: iOS
    /// drops one that is asked under an open one.
    func presentsInSettings(_ isUp: Bool) -> some View {
        modifier(PresentsInSettings(isUp: isUp))
    }
}

private struct PresentsInSettings: ViewModifier {
    let isUp: Bool
    @Environment(LibraryModel.self) private var library: LibraryModel?
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .onChange(of: isUp, initial: true) { _, isUp in
                if isUp { library?.settingsPresentations.insert(id) } else { library?.settingsPresentations.remove(id) }
            }
            .onDisappear { library?.settingsPresentations.remove(id) }
    }
}
