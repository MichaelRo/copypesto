// SPDX-License-Identifier: MIT
import AppKit
import CoreGraphics
import PestoCore

/// Finds the System Settings window from the window list, which gives bounds without any permission. It keeps to the
/// window it found first: the + button opens a file chooser of its own, and the companion must not jump to that.
@MainActor
struct SystemSettingsWindow {
    static let bundleID = "com.apple.systempreferences"
    /// Apps that come forward while the person is still at it: Pesto itself, Finder for the icon, and the two that ask
    /// for Touch ID or the password.
    private static let companions: Set<String> = [
        "com.apple.finder", "com.apple.SecurityAgent", "com.apple.LocalAuthentication.UIAgent"
    ]

    private var number: CGWindowID?

    static var isInFront: Bool {
        NSWorkspace.shared.frontmostApplication?.bundleIdentifier == bundleID
    }

    mutating func observe() -> PermissionCompanion.Settings {
        // A test never opens System Settings: the panel then guides as if its window could not be found.
        guard LaunchMode.current.usesSystemIntegrations else { return .running(window: nil, isInFront: true) }
        guard let app = NSRunningApplication.runningApplications(withBundleIdentifier: Self.bundleID).first else {
            return .notRunning
        }
        let front = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        let isInFront = front == nil || front == Self.bundleID || front == Bundle.main.bundleIdentifier
            || front.map(Self.companions.contains) == true
        return .running(window: frame(ownedBy: app.processIdentifier), isInFront: isInFront)
    }

    private mutating func frame(ownedBy process: pid_t) -> CGRect? {
        guard let primary = NSScreen.screens.first,
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
              as? [[String: Any]] else { return nil }
        let windows = list.compactMap { Self.window(from: $0, ownedBy: process) }
        let known = windows.first { $0.number == number }
        guard let found = known ?? windows.max(by: { $0.area < $1.area }) else { return nil }
        number = found.number
        return ScreenCoordinates.cocoaRect(fromAX: found.bounds, primaryScreenHeight: primary.frame.height)
    }

    private struct Window {
        let number: CGWindowID
        let bounds: CGRect
        var area: CGFloat {
            bounds.width * bounds.height
        }
    }

    private static func window(from info: [String: Any], ownedBy process: pid_t) -> Window? {
        guard (info[kCGWindowOwnerPID as String] as? NSNumber)?.int32Value == process,
              (info[kCGWindowLayer as String] as? NSNumber)?.intValue == 0,
              let number = (info[kCGWindowNumber as String] as? NSNumber)?.uint32Value,
              let dictionary = info[kCGWindowBounds as String] as? NSDictionary,
              let bounds = CGRect(dictionaryRepresentation: dictionary as CFDictionary),
              bounds.width > 200, bounds.height > 200 else { return nil }
        return Window(number: number, bounds: bounds)
    }
}
