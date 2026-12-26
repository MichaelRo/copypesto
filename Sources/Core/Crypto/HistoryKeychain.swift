// SPDX-License-Identifier: MIT
import Foundation
import Security

/// The Mac's way to the history's key at launch: look without asking, then ask once, when the person says so. Every
/// other key this install reads is asked for in the same go, so macOS does not come back later with one of those.
public struct HistoryKeychain: Sendable {
    private let otherAccounts: @Sendable () -> [String]
    private let secrets: any SecretStoring
    private let keep: @Sendable (String, Data) -> Bool

    /// `otherAccounts` is asked for each time: which items are there is not known while the keychain is locked. `keep`
    /// is given what the person let Pesto read, and answers whether it was put where macOS never asks.
    public init(
        otherAccounts: @escaping @Sendable () -> [String] = { [] }, secrets: any SecretStoring = KeychainSecretStore(),
        keep: @escaping @Sendable (String, Data) -> Bool = { _, _ in false }
    ) {
        self.otherAccounts = otherAccounts
        self.secrets = secrets
        self.keep = keep
    }

    public func access() -> HistoryKeyAccess {
        guard KeychainQuestions.isUnlocked != false else { return .locked }
        let access = BlobEncryption.historyKeyAccess()
        return access == .absent && hasUnmovedLegacyKey ? .needsApproval : access
    }

    /// For an install that holds no history yet: a key another copy of Pesto left opens nothing here, so nobody is
    /// asked about it, and it is left where it is.
    public func passOverLeftoverKey() {
        if access() == .needsApproval { HistoryKeyAccount.startNew() }
    }

    /// macOS asks for the keychain's own password; Pesto never sees it.
    public func unlock() {
        _ = KeychainQuestions.asking { KeychainQuestions.unlock() }
    }

    public func ask() -> KeyApproval.Answer {
        if hasUnmovedLegacyKey {
            KeychainQuestions.asking { _ = LegacyKeyMove(secrets: secrets).run(keepsOld: true) }
            if hasUnmovedLegacyKey { return .refused }
        }
        let answer = BlobEncryption().askForKey()
        guard answer != .refused else { return answer }
        return askForOthers() ? answer : .once
    }

    /// Whether every other key opens by itself from here on. A no leaves that one closed.
    func askForOthers() -> Bool {
        let accounts = otherAccounts()
        let open = KeychainQuestions.asking {
            accounts.filter { account in
                do {
                    guard let data = try secrets.read(service: AppIdentity.keychainService, account: account) else {
                        return true
                    }
                    return keep(account, data)
                } catch {
                    return false
                }
            }
        }
        return !accounts.contains { !open.contains($0) && isClosed($0) }
    }

    /// How many of the keys macOS will want a yes for, so the page can say that it asks more than once.
    public func questionCount() -> Int {
        otherAccounts().count(where: isClosed) + (access() == .needsApproval ? 1 : 0)
    }

    private var hasUnmovedLegacyKey: Bool {
        HistoryKeyAccount.current == AppIdentity.blobKeyAccount && BlobEncryption
            .keyPresence() == .absent && BlobEncryption.keyPresence(
                service: AppIdentity.legacyKeychainService,
                account: AppIdentity.legacyBlobKeyAccount
            ) == .present
    }

    private func isClosed(_ account: String) -> Bool {
        KeychainQuestions.silently {
            do {
                _ = try secrets.read(service: AppIdentity.keychainService, account: account)
                return false
            } catch {
                return true
            }
        }
    }

    /// The other items this install reads by itself, given what is turned on. An item left from a feature that is off
    /// is never read, so nobody is asked about it.
    public static func accountsInUse(
        stored: [String], hasDeviceID: Bool, backsUp: Bool, syncs: Bool
    )
    -> [String] {
        let prefix = AppIdentity.bundleID
        return stored.filter { account in
            switch account {
            case AppIdentity.deviceIDAccount: !hasDeviceID && (backsUp || syncs)
            case "\(prefix).backupKey": backsUp
            case "\(prefix).syncDeviceKeys", AppIdentity.syncDevicePQKeysAccount: syncs
            default: syncs && account.hasPrefix("\(prefix).syncKey.")
            }
        }
    }

    /// The names of Pesto's items. Reading names never makes macOS ask.
    public static func storedAccounts() -> [String] {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: AppIdentity.keychainService,
            kSecReturnAttributes as String: true,
            kSecMatchLimit as String: kSecMatchLimitAll
        ]
        var items: CFTypeRef?
        guard KeychainQuestions.copyMatching(AppKeychainGroup.pinned(query), &items) == errSecSuccess,
              let items = items as? [[String: Any]] else { return [] }
        return items.compactMap { $0[kSecAttrAccount as String] as? String }.sorted()
    }
}
