// SPDX-License-Identifier: MIT
import SwiftUI

struct LibrarySettingsMenu: View {
    @Environment(LibraryModel.self) private var library

    var body: some View {
        Menu {
            Button("Keyboard & AutoFill", systemImage: "keyboard") {
                library.settingsDestination = .keyboard
                library.showsSettings = true
            }
            Button("Set Up Keyboard & AutoFill\u{2026}", systemImage: "text.badge.checkmark") {
                library.showsQuickInsertSetup = true
            }
            Button("Sync", systemImage: "arrow.triangle.2.circlepath") {
                library.settingsDestination = .sync
                library.showsSettings = true
            }
        } label: {
            Label("Settings", systemImage: "gearshape")
        } primaryAction: {
            library.showsSettings = true
        }
        .accessibilityIdentifier(MobileAccessibilityID.settingsButton)
    }
}
