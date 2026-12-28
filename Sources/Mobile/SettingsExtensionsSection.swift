// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

struct SettingsExtensionsSection: View {
    @Environment(MobileAppState.self) private var appState

    var body: some View {
        Section {
            NavigationLink(value: LibraryModel.SettingsDestination.keyboard) {
                LabeledContent(
                    "Keyboard & AutoFill",
                    value: appState.quickInsertStatus.isAnyOn ? String(localized: "On") : String(localized: "Set Up")
                )
            }
            NavigationLink(value: LibraryModel.SettingsDestination.snippets) {
                Label("Snippets", systemImage: "curlybraces")
            }
            WidgetsToggle()
        } header: {
            SettingsSectionHeader(title: "Extensions", symbol: "puzzlepiece.extension")
        } footer: {
            WidgetsToggle.footer
        }
    }
}

struct SettingsWidgetsSection: View {
    var body: some View {
        Section {
            WidgetsToggle()
        } header: {
            SettingsSectionHeader(title: "Widgets", symbol: "square.grid.2x2")
        } footer: {
            WidgetsToggle.footer
        }
    }
}

private struct WidgetsToggle: View {
    @Environment(MobileAppState.self) private var appState
    @AppStorage(Setting.widgetsEnabled) private var widgetsEnabled: Bool

    static var footer: some View {
        Text("Secrets and explicit clips never appear in widgets. Edit a widget to choose what it shows.")
    }

    var body: some View {
        Toggle("Clips in widgets", isOn: $widgetsEnabled)
            .accessibilityIdentifier(MobileAccessibilityID.widgetsToggle)
            .onChange(of: widgetsEnabled) { _, on in
                Task {
                    if on {
                        await appState.refreshWidgetPresence()
                    } else {
                        appState.removeWidget()
                    }
                }
            }
        if widgetsEnabled {
            Text("\(MobileOSName.current) controls whether widgets can show clips while your device is locked.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
    }
}
