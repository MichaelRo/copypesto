// SPDX-License-Identifier: MIT
import AuthenticationServices
import UIKit

/// iOS's AutoFill settings, where Pesto is switched on; where that fails, the app's own settings page.
enum AutoFillSettings {
    static let path = String(localized: "Settings \u{2192} General \u{2192} AutoFill & Passwords")

    @MainActor
    static func open() async {
        do {
            try await ASSettingsHelper.openCredentialProviderAppSettings()
        } catch {
            guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
            await UIApplication.shared.open(url)
        }
    }
}
