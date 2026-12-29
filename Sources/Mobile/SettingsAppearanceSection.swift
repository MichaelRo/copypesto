// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

struct SettingsAppearanceSection: View {
    @Environment(MobileAppState.self) private var appState
    @Environment(\.colorScheme) private var colorScheme
    @AppStorage(Setting.appTheme) private var theme: String
    @AppStorage(Setting.appThemeDark) private var darkTheme: String
    @AppStorage(Setting.accentColorHex) private var accentColorHex: String
    @AppStorage(Setting.appearanceMode) private var appearance: String

    var body: some View {
        Section {
            MobileThemeCards(selection: activeThemeBinding)
                .onChange(of: theme) {
                    appState.writeQuickInsert()
                    Task { await appState.writeWidget() }
                }
                .onChange(of: darkTheme) {
                    appState.writeQuickInsert()
                    Task { await appState.writeWidget() }
                }
                .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
            MobileAppearancePicker(
                selection: $appearance, lightTheme: AppTheme(stored: theme), darkTheme: AppTheme(stored: darkTheme)
            )
            .alignmentGuide(.listRowSeparatorLeading) { $0[.leading] }
            MobileAccentPicker(selection: $accentColorHex, theme: theme, darkTheme: darkTheme)
                .onChange(of: accentColorHex) {
                    appState.writeQuickInsert()
                    Task { await appState.writeWidget() }
                }
            MobileAppIconToggle()
        } header: {
            SettingsSectionHeader(title: "Appearance", symbol: "paintpalette")
        } footer: {
            Text(
                "When Match App Icon is on, \(MobileOSName.current) asks you to confirm each Home Screen icon change."
            )
        }
    }

    private var activeThemeBinding: Binding<String> {
        Binding(
            get: { AppTheme.resolve(light: theme, dark: darkTheme, isDark: colorScheme == .dark).rawValue },
            set: { newValue in
                if colorScheme == .dark {
                    darkTheme = newValue
                } else {
                    theme = newValue
                }
            }
        )
    }
}
