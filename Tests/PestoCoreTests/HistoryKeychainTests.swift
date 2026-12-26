// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation
import Security
import Synchronization
import Testing
@testable import PestoCore

@Suite("The other keys macOS asks about in the same go")
struct HistoryKeychainTests {
    private static let backup = "\(AppIdentity.bundleID).backupKey"
    private static let sync = "\(AppIdentity.bundleID).syncDeviceKeys"

    private let answers = KeychainAnswers()

    private func keychain(_ items: FakeSecrets, _ accounts: [String]) -> HistoryKeychain {
        HistoryKeychain(
            sample: .none, otherAccounts: { accounts }, secrets: items, answers: answers,
            vault: HistoryKeyVault(items: FakeKeyItems([
                AppIdentity.blobKeyAccount: .open(SymmetricKey(size: .bits256))
            ]).items)
        )
    }

    @Test("a closed backup or sync key brings the page although the history opens, also when it is the device ID")
    func whenOnlyAnotherKeyIsClosed_thenThePageAsks() {
        for account in [Self.backup, Self.sync, AppIdentity.deviceIDAccount] {
            let keychain = keychain(FakeSecrets([account]), [account])
            #expect(keychain.access() == .needsApproval)
            #expect(keychain.questionCount() == 1)
        }
        #expect(keychain(FakeSecrets([]), [Self.backup]).access() == .ready)
    }

    @Test("a yes for now is used until Pesto quits, and macOS is asked once for each key")
    func whenAllowedOnce_thenNotAskedAgain() {
        let items = FakeSecrets([Self.backup, Self.sync])
        let keychain = keychain(items, [Self.backup, Self.sync])

        #expect(keychain.questionCount() == 2)
        #expect(keychain.ask() == .once)
        #expect(keychain.access() == .ready)
        #expect(items.asked == [Self.backup, Self.sync])
        #expect(answers
            .answer(service: AppIdentity.keychainService, account: Self.backup) == .allowed(FakeSecrets.data))
    }

    @Test("Always Allow lasts, and so does a device ID that was read once")
    func whenAlwaysAllowed_thenItLasts() {
        #expect(keychain(FakeSecrets([Self.backup], answer: .always), [Self.backup]).ask() == .always)
        #expect(keychain(FakeSecrets([AppIdentity.deviceIDAccount]), [AppIdentity.deviceIDAccount]).ask() == .always)
    }

    @Test("a no lets Pesto go on without that key, and does not come back before the next launch")
    func whenRefused_thenTheRestGoesOn() {
        let items = FakeSecrets([Self.backup, Self.sync], answer: .refused)
        let keychain = keychain(items, [Self.backup, Self.sync])

        #expect(keychain.ask() == .once)
        #expect(keychain.access() == .ready)
        #expect(keychain.ask() == .always)
        #expect(items.asked == [Self.backup, Self.sync])
    }

    @Test("the stores of backup and sync read the person's answer, and a new item replaces it")
    func whenAnswered_thenTheStoresGoByIt() throws {
        let store = KeychainSecretStore(answers: answers)
        let service = "net.copypesto.tests.\(UUID())"
        defer { store.delete(service: service, account: "key") }

        answers.remember(.allowed(FakeSecrets.data), service: service, account: "key")
        #expect(try store.read(service: service, account: "key") == FakeSecrets.data)
        answers.remember(.refused, service: service, account: "key")
        #expect(throws: KeychainSecretStore.Failure.self) { try store.read(service: service, account: "key") }
        store.delete(service: service, account: "key")
        #expect(try store.read(service: service, account: "key") == nil)
    }
}

/// Keys of another copy of Pesto: closed to a silent read.
private final class FakeSecrets: SecretStoring {
    static let data = Data("secret".utf8)

    private struct State {
        var closed: Set<String>
        var asked: [String] = []
    }

    private let state: Mutex<State>
    private let answer: FakeKeyItems.Answer

    init(_ closed: Set<String>, answer: FakeKeyItems.Answer = .once) {
        state = Mutex(State(closed: closed))
        self.answer = answer
    }

    var asked: [String] {
        state.withLock { $0.asked }
    }

    func read(service _: String, account: String) throws -> Data? {
        try state.withLock { state in
            guard state.closed.contains(account) else { return Self.data }
            guard KeychainQuestions.isAsking else {
                throw KeychainSecretStore.Failure(status: errSecInteractionNotAllowed)
            }
            state.asked.append(account)
            if answer == .always { state.closed.remove(account) }
            guard answer != .refused else { throw KeychainSecretStore.Failure(status: errSecAuthFailed) }
            return Self.data
        }
    }

    func write(_: Data, service _: String, account _: String) throws {}
    func delete(service _: String, account _: String) {}
}
