// SPDX-License-Identifier: MIT
import AppKit
import os
import PestoCore
import SwiftData

extension AppDelegate {
    /// Runs `then` once the history's key can be read or made without macOS asking: at once on nearly every launch, and
    /// after the Keychain page when macOS has a question. Nothing in Pesto uses a key before this.
    func settleKeychain(then: @escaping () -> Void) {
        guard LaunchMode.current.usesSystemIntegrations else { return then() }
        let keychain = historyKeychain
        let isFirstRun = isFirstRun
        switch isFirstRun ? Self.accessPassingOverLeftovers(keychain) : keychain.access() {
        case .ready, .absent, .opensNothing:
            KeychainQuestions.allow()
            then()
        case .locked where isFirstRun:
            // Nothing needs the key until the welcome's button makes it, so the welcome opens first and says this
            // there.
            let asker = KeychainPageController.Asker(
                access: { Self.accessPassingOverLeftovers(keychain) },
                unlock: { keychain.unlock() }, ask: { keychain.ask() }
            )
            appState.welcomeKeychain = asker
            settleOnceUnlocked(asker)
            then()
        case let access:
            showKeychainPage(access: access) {
                KeychainQuestions.allow()
                then()
            }
        }
    }

    /// The keychain can be unlocked from anywhere, also after the welcome was closed: copies are kept from then on.
    private func settleOnceUnlocked(_ asker: KeychainPageController.Asker) {
        Task { [appState] in
            while appState.welcomeKeychain != nil {
                try? await Task.sleep(for: .seconds(1))
                let access = await Task.detached { asker.access() }.value
                if access == .ready || access == .absent { appState.settleWelcomeKeychain() }
            }
        }
    }

    private nonisolated static func accessPassingOverLeftovers(_ keychain: HistoryKeychain) -> HistoryKeyAccess {
        do {
            try keychain.passOverLeftoverKey()
        } catch {
            logger.error("Could not pass over an older key: \(error.localizedDescription, privacy: .public)")
        }
        return keychain.access()
    }

    /// No welcome finished and nothing stored, in a history that is really the one on disk.
    private var isFirstRun: Bool {
        guard !AppDefaults.store.value(for: Setting.hasOnboarded), appState.storeIsOnDisk,
              let container = appState.historyContainer else { return false }
        return KeyStartupDecision.holdsNoHistory(in: ModelContext(container))
    }

    func showKeychainPage(access: HistoryKeyAccess, then: @escaping () -> Void) {
        appState.isEncryptionKeyUnresolved = true
        // The rest of launch waits, so what this one window needs is set up here.
        applyAppearance()
        setupMainMenu()
        let page = KeychainPageController(
            access: access, asker: .init(historyKeychain)
        ) { [weak self] in
            guard let self else { return }
            keychainPage = nil
            appState.isEncryptionKeyUnresolved = false
            updateActivationPolicy()
            then()
        }
        keychainPage = page
        NSApp.setActivationPolicy(.regular)
        bringToFront(page.show())
    }

    /// While the page is up there is no history to show, so it comes forward in place of the window that was asked for.
    func keychainPageComesFirst() -> Bool {
        guard let window = keychainPage?.window else { return false }
        bringToFront(window)
        return true
    }

    private var historyKeychain: HistoryKeychain {
        HistoryKeychain(
            sample: appState.historyContainer.map { KeyStartupDecision.sample(in: ModelContext($0)) } ?? .none,
            otherAccounts: {
                let defaults = AppDefaults.store
                return HistoryKeychain.accountsInUse(
                    hasDeviceID: !defaults.value(for: Setting.deviceID).isEmpty,
                    backsUp: AutoBackupSettings(defaults: defaults).isEnabled,
                    syncs: defaults.value(for: Setting.syncEnabled)
                )
            }
        )
    }
}
