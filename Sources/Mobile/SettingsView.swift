// SPDX-License-Identifier: MIT
import SwiftUI

/// The few settings the iOS app has, as one list on an iPhone. What only a Mac does (shortcuts, the login item, app
/// exclusions) is not here.
struct SettingsView: View {
    let close: () -> Void
    @Environment(\.pestoAccent) private var accent

    var body: some View {
        Form {
            SettingsAppearanceSection()
            SettingsHistorySection()
            SettingsPrivacySection()
            OtherDevicesSection()
            AppleIntelligenceSection()
            SettingsExtensionsSection()
            SettingsHiddenCollectionsSection()
            SettingsDataSection()
            SettingsSupportSection()
            SettingsClearSection()
            SettingsSetupSection(close: close)
        }
        .tint(accent)
        .navigationTitle("Settings")
    }
}

/// One page of the iPad's Settings.
struct SettingsPageView: View {
    let page: SettingsPage
    let close: () -> Void
    @Environment(\.pestoAccent) private var accent

    var body: some View {
        switch page {
        case .keyboard: KeyboardSettingsView()
        case .snippets: SnippetsSettingsView()
        default:
            Form { sections }
                .id(page)
                .environment(\.settingsPage, page)
                .tint(accent)
                .navigationTitle(page.title)
        }
    }

    @ViewBuilder
    private var sections: some View {
        switch page {
        case .appearance: SettingsAppearanceSection()
        case .history:
            SettingsHistorySection()
            SettingsHiddenCollectionsSection()
        case .privacy:
            SettingsPrivacySection()
            SettingsWidgetsSection()
            AppleIntelligenceSection()
        case .devices: OtherDevicesSection()
        case .data:
            SettingsDataSection()
            SettingsClearSection()
        case .support:
            SettingsSupportSection()
            SettingsSetupSection(close: close)
        case .keyboard, .snippets: EmptyView()
        }
    }
}

extension View {
    /// The theme's ground behind a Settings page or sheet, in place of the system's gray.
    func settingsGround() -> some View {
        modifier(SettingsGround())
    }
}

private struct SettingsGround: ViewModifier {
    @Environment(\.pestoSurface) private var ground

    func body(content: Content) -> some View {
        content.scrollContentBackground(.hidden).background(ground.ignoresSafeArea())
    }
}
