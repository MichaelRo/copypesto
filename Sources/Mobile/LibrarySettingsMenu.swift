// SPDX-License-Identifier: MIT
import SwiftUI

struct LibrarySettingsMenu: View {
    @Environment(LibraryModel.self) private var library

    var body: some View {
        Menu {
            Button("Keyboard & AutoFill", systemImage: "keyboard") {
                library.presentAfterMenu { library.openSettings(at: .keyboard) }
            }
            Button("Set Up Keyboard & AutoFill\u{2026}", systemImage: "text.badge.checkmark") {
                library.presentAfterMenu { library.showsQuickInsertSetup = true }
            }
            Button("Sync", systemImage: "arrow.triangle.2.circlepath") {
                library.presentAfterMenu { library.openSettings(at: .sync) }
            }
        } label: {
            Label("Settings", systemImage: "gearshape")
        } primaryAction: {
            library.openSettings()
        }
        .accessibilityIdentifier(MobileAccessibilityID.settingsButton)
    }
}
