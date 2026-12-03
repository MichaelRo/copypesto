// SPDX-License-Identifier: MIT
import AppKit
import CoreServices
import os
import PestoCore

extension AppDelegate {
    /// After an update Finder can keep the previous icon: Launch Services still holds the old bundle's record. Once per
    /// version and build, an installed copy asks it to read the bundle again. Never writes the icon into the bundle
    /// (`NSWorkspace.setIcon` breaks the signature, ADR 0013), and never touches a development copy.
    func refreshBundleRegistrationIfNewVersion() {
        guard LaunchMode.current.usesSystemIntegrations,
              InstallLocation.evaluate(bundlePath: Bundle.main.bundleURL.path) == .installed else { return }
        let url = Bundle.main.bundleURL
        let path = Bundle.main.bundlePath
        BundleRegistrationRefresh.runIfNeeded(info: Bundle.main.infoDictionary) {
            Task.detached(priority: .utility) {
                let status = LSRegisterURL(url as CFURL, true)
                await MainActor.run { NSWorkspace.shared.noteFileSystemChanged(path) }
                Logger(subsystem: AppIdentity.logSubsystem, category: "Launch")
                    .info("Launch Services re-registered the bundle: status \(status, privacy: .public)")
            }
        }
    }
}
