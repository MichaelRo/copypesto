// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation
import Security
import Testing
@testable import PestoCore

@Suite("Key recovery")
struct KeyRecoveryTests {
    @Test("a present key is always ready")
    func whenKeyPresent_thenReady() {
        #expect(KeyStartupDecision.judge(.ready, encryptedRowCount: 500) == .ready)
    }

    @Test("no key and no encrypted data is a fresh install")
    func whenNoKeyAndNoData_thenFreshInstall() {
        #expect(KeyStartupDecision.judge(.absent, encryptedRowCount: 0) == .freshInstall)
    }

    @Test("no key but encrypted rows means the history can no longer be read")
    func whenNoKeyButRows_thenKeyMissingWithExistingData() {
        #expect(KeyStartupDecision.judge(.absent, encryptedRowCount: 3) == .keyMissingWithExistingData)
    }

    @Test("an existing key is used whether or not minting is locked")
    func whenKeyExists_thenUsed() throws {
        let key = SymmetricKey(size: .bits256)

        #expect(try BlobEncryption.resolve(existing: key, mintingLocked: true) == .use(key))
        #expect(try BlobEncryption.resolve(existing: key, mintingLocked: false) == .use(key))
    }

    @Test("a missing key is minted only when minting is allowed")
    func whenKeyMissingAndUnlocked_thenMint() throws {
        #expect(try BlobEncryption.resolve(existing: nil, mintingLocked: false) == .mint)
    }

    @Test("a missing key with minting locked is refused, never replaced")
    func whenKeyMissingAndLocked_thenThrowsKeyMissing() {
        #expect(throws: BlobEncryption.Error.keyMissing) {
            try BlobEncryption.resolve(existing: nil, mintingLocked: true)
        }
    }

    @Test("only when no stored key opens the history is the person told so")
    func whenNoKeyOpensTheHistory_thenKeyDoesNotOpenHistory() {
        #expect(KeyStartupDecision.judge(.opensNothing, encryptedRowCount: 40) == .keyDoesNotOpenHistory)
        #expect(KeyStartupDecision.judge(.opensNothing, encryptedRowCount: 0) == .ready)
    }

    @Test("a new key that loses the race to an existing item is replaced by the stored one")
    func mintOrAdopt_adoptsTheStoredKeyOnDuplicate() throws {
        let stored = SymmetricKey(size: .bits256)
        let storedBytes = stored.withUnsafeBytes { Data($0) }
        let fresh = SymmetricKey(size: .bits256)

        let used = try BlobEncryption.mintOrAdopt(
            newKey: fresh, add: { _ in errSecDuplicateItem }, load: { storedBytes }
        )

        #expect(used.withUnsafeBytes { Data($0) } == storedBytes)
    }

    @Test("a new key is used when it is stored; a duplicate nobody can read is an error, not a guess")
    func mintOrAdopt_otherOutcomes() throws {
        let fresh = SymmetricKey(size: .bits256)
        #expect(try BlobEncryption.mintOrAdopt(newKey: fresh, add: { _ in errSecSuccess }, load: { nil }) == fresh)
        #expect(throws: BlobEncryption.Error.keychainAccessFailed(errSecDuplicateItem)) {
            try BlobEncryption.mintOrAdopt(newKey: fresh, add: { _ in errSecDuplicateItem }, load: { nil })
        }
        #expect(throws: BlobEncryption.Error.keychainAccessFailed(errSecAuthFailed)) {
            try BlobEncryption.mintOrAdopt(newKey: fresh, add: { _ in errSecAuthFailed }, load: { nil })
        }
    }
}
