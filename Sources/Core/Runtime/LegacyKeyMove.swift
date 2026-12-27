// SPDX-License-Identifier: MIT
import Foundation

/// Copies the history's key from the old bundle ID's Keychain item to the current one, and removes the old item only
/// when the history it opens has moved as well.
public struct LegacyKeyMove {
    private let secrets: any SecretStoring

    public init(secrets: any SecretStoring) {
        self.secrets = secrets
    }

    /// Looks for the current key by name only: reading it makes macOS ask for the person's password when another
    /// signature made it, and this runs before anything is on screen.
    public func run(keepsOld: Bool) -> LegacyIdentityMigration.KeyOutcome {
        let service = AppIdentity.keychainService
        let account = AppIdentity.blobKeyAccount
        do {
            if try secrets.holds(service: service, account: account) { return .alreadyCurrent }
            guard let key = try secrets.read(
                service: AppIdentity.legacyKeychainService, account: AppIdentity.legacyBlobKeyAccount
            ) else { return .nothingToMove }
            try secrets.write(key, service: service, account: account)
            guard try secrets.read(service: service, account: account) == key else { return .failed }
            guard !keepsOld else { return .movedKeepingOld }
            secrets.delete(service: AppIdentity.legacyKeychainService, account: AppIdentity.legacyBlobKeyAccount)
            return .moved
        } catch {
            return .failed
        }
    }
}
