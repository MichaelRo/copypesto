// SPDX-License-Identifier: MIT
import os
import PestoCore
import SwiftUI
import UIKit

/// The Home Screen icon follows the theme while Match App Icon is on (`AppIconMatching`), which on iOS starts off
/// (ADR 0076). iOS confirms every change with an alert, so the icon changes once, when Settings closes
/// (`LibraryPresentations`), not on every theme they look at; turning the switch on applies it at once, because that is
/// a deliberate act.
enum MobileAppIcon {
    private static let logger = Logger(subsystem: AppIdentity.logSubsystem, category: "AppIcon")

    @MainActor private static var isApplying = false

    @MainActor
    static func applyIfMatching(defaults: UserDefaults = AppDefaults.store) {
        guard LaunchMode.current.usesSystemIntegrations, !isApplying,
              UIApplication.shared.supportsAlternateIcons else { return }
        let isDark = currentIsDark(defaults: defaults)
        guard shouldApply(defaults: defaults, isDark: isDark, current: UIApplication.shared.alternateIconName) else {
            return
        }
        let wanted = iconName(defaults: defaults, isDark: isDark)
        isApplying = true
        Task {
            defer { isApplying = false }
            do {
                try await UIApplication.shared.setAlternateIconName(wanted)
            } catch {
                logger.error("The app icon did not change: \(String(describing: error), privacy: .public)")
            }
        }
    }

    static func shouldApply(defaults: UserDefaults, isDark: Bool, current: String?) -> Bool {
        defaults.value(for: Setting.matchesAppIcon) && current != iconName(defaults: defaults, isDark: isDark)
    }

    private static func iconName(defaults: UserDefaults, isDark: Bool) -> String? {
        AppIconMatching.icon(for: resolvedTheme(defaults: defaults, isDark: isDark), matches: true, current: .basil)
            .alternateIconName
    }

    static func resolvedTheme(defaults: UserDefaults = AppDefaults.store, isDark: Bool) -> AppTheme {
        AppTheme.resolve(
            light: defaults.value(for: Setting.appTheme),
            dark: defaults.value(for: Setting.appThemeDark),
            isDark: isDark
        )
    }

    @MainActor
    private static func currentIsDark(defaults: UserDefaults) -> Bool {
        switch AppearanceMode(rawValue: defaults.value(for: Setting.appearanceMode)) {
        case .dark:
            return true
        case .light:
            return false
        case .system, nil:
            let style = UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .first?
                .traitCollection
                .userInterfaceStyle
            return style == .dark
        }
    }
}

struct MobileAppIconToggle: View {
    @AppStorage(Setting.matchesAppIcon) private var matches: Bool

    var body: some View {
        Toggle("Match App Icon", isOn: $matches)
            .onChange(of: matches) { _, on in
                if on { MobileAppIcon.applyIfMatching() }
            }
            .disabled(!UIApplication.shared.supportsAlternateIcons)
    }
}
