// SPDX-License-Identifier: MIT
import AppKit
import PestoCore

/// The one way every "turn on auto-paste" in Pesto asks for the Accessibility permission.
@MainActor
enum AccessibilityPermission {
    private static let settingsURL =
        URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")

    /// Opens the Accessibility list with the companion beside it. System Settings does not list Pesto until it is
    /// added: the companion's icon does that, so macOS's own alert would only stand in the way. A copy the list cannot
    /// keep (a disk image, a quarantined copy) has no icon to offer, so there the alert adds it. With the permission
    /// already on, the panel alone says so.
    static func turnOn() {
        guard !AccessibilityAccess.isTrusted else { return PermissionCompanionController.shared.start() }
        if companionCanHelp {
            PermissionCompanionController.shared.start()
        } else {
            AccessibilityAccess.requestWithPrompt()
        }
        openList()
    }

    static func openList() {
        guard LaunchMode.current.usesSystemIntegrations, let settingsURL else { return }
        NSWorkspace.shared.open(settingsURL)
    }

    private static var companionCanHelp: Bool {
        switch InstallLocation.evaluate(bundlePath: Bundle.main.bundlePath) {
        case .installed, .development: true
        case .offerMove: false
        }
    }
}
