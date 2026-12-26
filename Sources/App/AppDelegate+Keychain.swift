// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SwiftData

extension AppDelegate {
    /// Runs `then` once the history's key can be read or made without macOS asking: at once on nearly every launch, and
    /// after the Keychain page when macOS has a question. Nothing in Pesto reads a key before this.
    func settleKeychain(then: @escaping () -> Void) {
        guard LaunchMode.current.usesSystemIntegrations else { return then() }
        let keychain = historyKeychain
        let isFirstRun = isFirstRun
        if isFirstRun { keychain.passOverLeftoverKey() }
        switch keychain.access() {
        case .ready, .absent:
            KeychainQuestions.allow()
            then()
        case .locked where isFirstRun:
            // Nothing needs the key until the welcome's button makes it, so the welcome opens first and says this
            // there.
            appState.welcomeKeychain = .init(
                access: {
                    keychain.passOverLeftoverKey()
                    return keychain.access()
                },
                unlock: { keychain.unlock() }, ask: { keychain.ask() }
            )
            then()
        case let access:
            showKeychainPage(access: access) {
                KeychainQuestions.allow()
                then()
            }
        }
    }

    /// No welcome finished and nothing stored, in a history that is really the one on disk.
    private var isFirstRun: Bool {
        guard !AppDefaults.store.value(for: Setting.hasOnboarded), appState.storeIsOnDisk,
              let container = appState.historyContainer else { return false }
        return KeyStartupDecision.holdsNoHistory(in: ModelContext(container))
    }

    func showKeychainPage(access: HistoryKeyAccess, then: @escaping () -> Void) {
        appState.isEncryptionKeyUnresolved = true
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

    private var historyKeychain: HistoryKeychain {
        HistoryKeychain(otherAccounts: {
            let defaults = AppDefaults.store
            return HistoryKeychain.accountsInUse(
                stored: HistoryKeychain.storedAccounts(),
                hasDeviceID: !defaults.value(for: Setting.deviceID).isEmpty,
                backsUp: AutoBackupSettings(defaults: defaults).isEnabled,
                syncs: defaults.value(for: Setting.syncEnabled)
            )
        }, keep: { DeviceIdentity.keep(account: $0, data: $1) })
    }
}
