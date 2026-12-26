// SPDX-License-Identifier: MIT
import AppKit
import PestoCore

extension AppDelegate {
    /// A `.pestobackup` file handed to the app by Finder or a double click. It only fills in the restore sheet: the
    /// passphrase, the preview and the Restore button stay the person's (ADR 0010). During launch it waits, and the
    /// lost-key window takes it if that is what launch shows.
    func openBackupFile(_ url: URL) {
        appState.pendingRestoreFile = url
        if launchFinished { presentPendingRestore() }
    }

    func presentPendingRestore() {
        guard appState.pendingRestoreFile != nil, appState.keyRecoveryWindow == nil else { return }
        guard AppDefaults.store.value(for: Setting.hasOnboarded), !appState.isEncryptionKeyUnresolved else {
            appState.pendingRestoreFile = nil
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = String(localized: "Couldn\u{2019}t open the backup.")
            alert.informativeText = String(localized: "Finish setting up Pesto first, then open the file again.")
            alert.addButton(withTitle: String(localized: "OK"))
            NSApp.activate()
            alert.runModal()
            return
        }
        appState.pendingSettingsSection = SettingsSection.data.rawValue
        openSettingsWindow()
    }
}
