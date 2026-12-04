// SPDX-License-Identifier: MIT
import Foundation

/// Decides when the app asks Launch Services to read its bundle again: once on the first launch of each version and
/// build. Finder keeps showing the previous icon of an updated app until that record is replaced.
public enum BundleRegistrationRefresh {
    /// "1.9.0 (190)": the version and the build, or nil when the bundle does not say both.
    public static func stamp(info: [String: Any]?) -> String? {
        guard let version = info?["CFBundleShortVersionString"] as? String, !version.isEmpty,
              let build = info?["CFBundleVersion"] as? String, !build.isEmpty else { return nil }
        return "\(version) (\(build))"
    }

    public static func shouldRefresh(stored: String, current: String?) -> Bool {
        guard let current else { return false }
        return stored != current
    }

    /// Calls `refresh` when this version and build have not been refreshed yet, then stores the stamp. The stamp is
    /// written after the request, never for a bundle whose version cannot be read.
    @discardableResult
    public static func runIfNeeded(
        info: [String: Any]?,
        defaults: UserDefaults = AppDefaults.store,
        refresh: () -> Void
    )
    -> Bool {
        let stored = defaults.value(for: Setting.bundleRegistrationStamp)
        guard let current = stamp(info: info), shouldRefresh(stored: stored, current: current) else { return false }
        refresh()
        defaults.set(current, for: Setting.bundleRegistrationStamp)
        return true
    }
}
