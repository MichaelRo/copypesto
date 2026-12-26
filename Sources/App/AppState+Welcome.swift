// SPDX-License-Identifier: MIT
import os
import PestoCore

private let welcomeLogger = Logger(subsystem: AppIdentity.logSubsystem, category: "Welcome")

extension AppState {
    /// The shelf's bar asks for the permission only when the welcome is not already asking.
    var asksForAccessibilityInShelf: Bool {
        !hasAccessibilityPermission && !isWelcomeOpen
    }

    /// The keychain is open and no older key stands in the way: from here on the history's key can be made.
    func settleWelcomeKeychain() {
        KeychainQuestions.allow()
        BlobEncryption.setMintingLocked(false)
        welcomeKeychain = nil
    }

    /// The practice page's Copy: on the clipboard and in the history at once, so the next press of the shortcut finds
    /// it even if the watcher has not looked yet (as `copyAIResult`).
    func copyWelcomeSample(_ sample: String) {
        writeText(sample, protected: false)
        welcomePractice.noteCopied()
        let shortcut = HotkeyDescription.spokenOverlay(
            storedKeyCode: AppDefaults.store.value(for: Setting.overlayHotkeyKeyCode),
            storedModifiers: AppDefaults.store.value(for: Setting.overlayHotkeyModifiers)
        )
        Announcer.announce(
            shortcut.isEmpty ? String(localized: "Copied")
                : String(localized: "Copied. Press \(shortcut) to open your shelf."),
            priority: .high
        )
        guard let service = storageService else { return }
        let capture = PasteboardCapture.text(sample, frontmostBundleID: AppIdentity.bundleID)
        Task {
            do {
                try await service.ingest(capture)
            } catch {
                welcomeLogger.error("Saving the sample clip failed: \(error.localizedDescription, privacy: .public)")
            }
        }
    }
}
