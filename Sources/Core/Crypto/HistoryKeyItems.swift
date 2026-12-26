// SPDX-License-Identifier: MIT
import Foundation
import Security

/// The Keychain items a history key can be in, handed in so that a test runs `HistoryKeyVault` on items of its own.
struct HistoryKeyItems {
    /// Pesto's account names, without reading what they hold. Never makes macOS ask.
    var accounts: @Sendable () throws -> [String]
    var read: @Sendable (_ item: HistoryKeySearch.Candidate, _ asking: Bool) -> HistoryKeySearch.Read
    var add: @Sendable (_ account: String, _ key: Data) -> OSStatus
    var update: @Sendable (_ account: String, _ key: Data) -> OSStatus
    /// Where the key was under the old bundle ID. Only a Mac has one, and only a Mac can hold keys of other copies.
    var legacy: HistoryKeySearch.Candidate?
    var deleteLegacy: @Sendable () -> Void
    var isUnlocked: @Sendable () -> Bool?

    static let service = AppIdentity.keychainService

    var canRename: Bool {
        legacy != nil
    }

    static let keychain = HistoryKeyItems(
        accounts: { try storedAccounts() },
        read: { item, asking in
            asking ? KeychainQuestions.asking { read(item) } : KeychainQuestions.silently { read(item) }
        },
        add: { account, key in
            KeychainQuestions.add(AppKeychainGroup.pinned(query(service, account).merging([
                // The name macOS shows if it ever asks about the item.
                kSecAttrLabel as String: "Pesto Encryption Key",
                kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
                kSecValueData as String: key
            ]) { $1 }))
        },
        update: { account, key in
            KeychainQuestions.silently {
                KeychainQuestions.update(
                    AppKeychainGroup.pinned(query(service, account)), [kSecValueData as String: key]
                )
            }
        },
        legacy: legacyItem,
        deleteLegacy: {
            guard let legacyItem else { return }
            _ = KeychainQuestions.silently {
                KeychainQuestions.delete(AppKeychainGroup.pinned(query(legacyItem.service, legacyItem.account)))
            }
        },
        isUnlocked: { KeychainQuestions.isUnlocked }
    )

    #if os(macOS)
    private static let legacyItem: HistoryKeySearch.Candidate? = .init(
        service: AppIdentity.legacyKeychainService, account: AppIdentity.legacyBlobKeyAccount
    )

    private static func storedAccounts() throws -> [String] {
        try KeychainSecretStore.accounts(service: service)
    }
    #else
    private static let legacyItem: HistoryKeySearch.Candidate? = nil

    private static func storedAccounts() throws -> [String] {
        [AppIdentity.blobKeyAccount]
    }
    #endif

    private static func query(_ service: String, _ account: String) -> [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account
        ]
    }

    private static func read(_ item: HistoryKeySearch.Candidate) -> HistoryKeySearch.Read {
        var found: CFTypeRef?
        let status = KeychainQuestions.copyMatching(AppKeychainGroup.pinned(query(item.service, item.account).merging([
            kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne
        ]) { $1 }), &found)
        return HistoryKeySearch.Read(status: status, data: found as? Data)
    }
}
