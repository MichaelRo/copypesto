// SPDX-License-Identifier: MIT
import Foundation
import Security
import Synchronization

/// Stable per-install device identifier. Used as a tiebreaker in cross-device ordering.
/// Kept in the preferences, which survive deleting the app as the Keychain does, so reading it never asks for a
/// Keychain password; an older install takes it from its Keychain item once.
public struct DeviceIdentity: Sendable {
    public let service: String
    public let account: String

    public init(service: String = AppIdentity.keychainService, account: String = AppIdentity.deviceIDAccount) {
        self.service = service
        self.account = account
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
            let loadLegacy = legacyLoader ?? { try identity.load() }
            guard let id = settled(Result { try loadLegacy() }, isUnlocked: KeychainQuestions.isUnlocked) else {
                return unavailableID
            }
            defaults.set(id, for: Setting.deviceID)
            return id
        }
    }

    private static let settling = Mutex(())

    /// An install from before the identity moved to the preferences takes it from the Keychain, without macOS asking.
    /// nil on a Keychain error, so that the next launch can still find the old id. An id that only the person's
    /// password would open is not worth that question: sync never used one (it came with the preferences), and the
    /// backup finds its file by its key.
    static func settled(_ legacy: Result<String?, any Error>, isUnlocked: Bool?) -> String? {
        switch legacy {
        case let .success(id):
            return id ?? UUID().uuidString
        case let .failure(error):
            guard case let BlobEncryption.Error.keychainAccessFailed(status) = error,
                  KeychainQuestions.needsPerson(status), isUnlocked == true else { return nil }
            return UUID().uuidString
        }
    }

    func load() throws -> String? {
        do {
            return try KeychainSecretStore().read(service: service, account: account)
                .flatMap { String(data: $0, encoding: .utf8) }
        } catch let failure as KeychainSecretStore.Failure {
            throw BlobEncryption.Error.keychainAccessFailed(failure.status)
        }
    }
}
