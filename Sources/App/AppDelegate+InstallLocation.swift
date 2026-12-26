// SPDX-License-Identifier: MIT
import AppKit
import PestoCore

extension AppDelegate {
    private static let diskImageExplanation = String(localized: """
    Pesto will copy itself to Applications, open the copy and eject the disk image. \
    Launch Pesto at login, updates and the paste permission all need one installed copy.
    """)

    private static let downloadsExplanation = String(localized: """
    Pesto will copy itself to Applications and open the copy. \
    Launch Pesto at login, updates and the paste permission all need one installed copy.
    """)

    /// Offers to move a copy that was opened from a disk image or the Downloads folder into Applications, then opens
    /// that copy and quits. Returns true when the app is on its way out. Normal launches only.
    @discardableResult
    func offerToMoveToApplicationsIfNeeded() -> Bool {
        let path = Bundle.main.bundleURL.path
        guard !AppDefaults.store.value(for: Setting.installPromptSuppressed),
              case let .offerMove(source) = InstallLocation.evaluate(bundlePath: path) else { return false }
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = String(localized: "Move Pesto to your Applications folder?")
        alert.informativeText = source == .diskImage ? Self.diskImageExplanation : Self.downloadsExplanation
        alert.addButton(withTitle: String(localized: "Move to Applications"))
        alert.addButton(withTitle: String(localized: "Not Now"))
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = String(localized: "Don\u{2019}t ask again")
        let answer = alert.runModal()
        if alert.suppressionButton?
            .state == .on { AppDefaults.store.set(true, for: Setting.installPromptSuppressed) }
        guard answer == .alertFirstButtonReturn else { return false }
        return moveToApplications(from: source)
    }

    private func moveToApplications(from source: InstallLocation.Source) -> Bool {
        do {
            let installed = try AppInstaller.install(
                bundle: Bundle.main.bundleURL, into: AppInstaller.destinationFolder()
            )
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.createsNewApplicationInstance = true
            NSWorkspace.shared.openApplication(at: installed, configuration: configuration) { _, error in
                let opened = error == nil
                Task { @MainActor in Self.finishMove(opened: opened, from: source) }
            }
            return true
        } catch {
            Self.explain(
                String(localized: "Pesto could not be moved"),
                String(localized: "Drag Pesto into your Applications folder in Finder, then open it from there.")
            )
            return false
        }
    }

    /// This copy only leaves once the new one is running: a person who refused macOS's question would otherwise be left
    /// with no Pesto at all.
    private static func finishMove(opened: Bool, from source: InstallLocation.Source) {
        guard opened else {
            return explain(
                String(localized: "Pesto is in your Applications folder, but did not open"),
                String(localized: "Open it from there. You can then quit this copy and eject the disk image.")
            )
        }
        if source == .diskImage { ejectDiskImageAfterQuitting() }
        NSApp.terminate(nil)
    }

    private static func explain(_ message: String, _ detail: String) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = message
        alert.informativeText = detail
        alert.runModal()
    }

    private static func ejectDiskImageAfterQuitting() {
        guard let volume = DiskImageEjection.volume(of: Bundle.main.bundleURL) else { return }
        let task = Process()
        task.executableURL = DiskImageEjection.shell
        task.arguments = DiskImageEjection.arguments(
            volume: volume, waitingFor: ProcessInfo.processInfo.processIdentifier
        )
        do {
            try task.run()
        } catch {
            logger.error("Could not eject the disk image: \(error.localizedDescription, privacy: .public)")
        }
    }
}
