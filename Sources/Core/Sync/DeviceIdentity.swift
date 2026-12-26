// SPDX-License-Identifier: MIT
import Foundation
import Security
import Synchronization

/// Stable per-install device identifier. Used as a tiebreaker in cross-device ordering.
/// Kept in the preferences, which survive deleting the app as the Keychain does, so reading it never asks for a
/// Keychain password; `loadOrCreate` is the legacy home an older install is read from once.
public struct DeviceIdentity: Sendable {
    public let service: String
    public let account: String

    public init(service: String = AppIdentity.keychainService, account: String = AppIdentity.deviceIDAccount) {
        self.service = service
        self.account = account
    }

    public func loadOrCreate() throws -> String {
        if let existing = try load() { return existing }
        try store(UUID().uuidString)
        // The add tolerates an existing item, so the stored value is the identity, not the one just made.
        guard let stored = try load() else { throw BlobEncryption.Error.keychainAccessFailed(errSecDuplicateItem) }
        return stored
    }

    /// Sentinel returned when reading the legacy Keychain identity fails; callers skip sync and backup until readable.
    public static let unavailableID = "unknown"

    /// The identity this process uses: the Keychain's in the app, and a fixed one per session under a test launch,
    /// which must not read the login Keychain (an item made by another build blocks the reader on an access prompt, as
    /// the restore window of the key-loss UI test did).
    public static func current(
        configuration: RuntimeConfiguration = .current,
        identity: DeviceIdentity = DeviceIdentity(),
        defaults: UserDefaults = AppDefaults.store,
        legacyLoader: (() throws -> String?)? = nil
    )
    -> String {
        guard configuration.mode.usesSystemIntegrations else { return "uitest-device-\(configuration.session)" }
        // One at a time: storage and sync both ask on a first launch, and two new ids would make two devices of it.
        return settling.withLock { _ in
            let saved: String = defaults.value(for: Setting.deviceID)
            if !saved.isEmpty { return saved }
            let loadLegacy = legacyLoader ?? { try KeychainQuestions.silently { try identity.load() } }
            guard let id = settled(
                Result { try loadLegacy() }, isUnlocked: KeychainQuestions.isUnlocked,
                isNeeded: defaults.value(for: Setting.syncEnabled) || defaults.value(for: Setting.autoBackupEnabled)
            ) else { return unavailableID }
            defaults.set(id, for: Setting.deviceID)
            return id
        }
    }

    private static let settling = Mutex(())

    /// An install from before the identity moved to the preferences takes it from the Keychain, without macOS asking.
    /// nil on a Keychain error, so that the next launch can still find the old id. An id that only the person's
    /// password would open is worth that question to sync and backup, which know this Mac by it (the Keychain page asks
    /// for it then); to anyone else a new id is as good.
    static func settled(_ legacy: Result<String?, any Error>, isUnlocked: Bool?, isNeeded: Bool) -> String? {
        switch legacy {
        case let .success(id):
            return id ?? UUID().uuidString
        case let .failure(error):
            guard case BlobEncryption.Error.keychainAccessFailed(errSecInteractionNotAllowed) = error,
                  isUnlocked == true, !isNeeded else { return nil }
            return UUID().uuidString
        }
    }

    /// Keeps the id read with the person's yes, so macOS is never asked about that item again.
    public static func keep(account: String, data: Data, defaults: UserDefaults = AppDefaults.store) -> Bool {
        guard account == AppIdentity.deviceIDAccount, let id = String(data: data, encoding: .utf8), !id.isEmpty else {
            return false
        }
        defaults.set(id, for: Setting.deviceID)
        return true
    }

    func load() throws -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = KeychainQuestions.copyMatching(AppKeychainGroup.pinned(query), &item)
        switch status {
        case errSecSuccess:
            guard let data = item as? Data,
                  let s = String(data: data, encoding: .utf8) else { return nil }
            return s
        case errSecItemNotFound:
            return nil
        default:
            throw BlobEncryption.Error.keychainAccessFailed(status)
        }
    }

    func store(_ value: String) throws {
        let attrs: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly,
            kSecValueData as String: Data(value.utf8)
        ]
        let status = KeychainQuestions.add(AppKeychainGroup.pinned(attrs))
        guard status == errSecSuccess || status == errSecDuplicateItem else {
            throw BlobEncryption.Error.keychainAccessFailed(status)
        }
    }
}
