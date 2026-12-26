// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import Pesto
@testable import PestoCore

/// Regression: hosted tests ran StorageService against the user's real Keychain
/// key. In a hosted run BlobEncryption must use the in-memory key and create no Keychain item.
@Suite("Hosted Keychain isolation")
struct HostedKeychainIsolationTests {
    @Test("encrypting in a hosted test run never creates a Keychain item")
    func whenEncryptingInHostedRun_thenNoKeychainItem() throws {
        let accounts = try KeychainSecretStore.accounts(service: AppIdentity.keychainService)
        let encryption = BlobEncryption()

        let envelope = try encryption.encrypt(Data("secret".utf8))

        #expect(try encryption.decrypt(envelope) == Data("secret".utf8))
        #expect(try KeychainSecretStore.accounts(service: AppIdentity.keychainService) == accounts)
    }
}
