// SPDX-License-Identifier: MIT
import Foundation
import Security
import Synchronization
import Testing
@testable import PestoCore

@Suite("The keys of backup and sync are asked for only from their own button")
struct FeatureKeysTests {
    private static let names = ["backupKey", "syncDeviceKeys"]

    private final class Lock: Sendable {
        private let state: Mutex<(isUnlocked: Bool, unlocks: Int)>
        private let opens: Bool

        init(isUnlocked: Bool, opens: Bool = true) {
            state = Mutex((isUnlocked, 0))
            self.opens = opens
        }

        var unlocks: Int {
            state.withLock { $0.unlocks }
        }

        var keychain: FeatureKeys.LoginKeychain {
            FeatureKeys.LoginKeychain(
                isUnlocked: { self.state.withLock { $0.isUnlocked } },
                unlock: {
                    self.state.withLock { state in
                        state.unlocks += 1
                        state.isUnlocked = self.opens
                    }
                }
            )
        }
    }

    @MainActor
    private final class Person {
        var told: [FeatureKeys.Need] = []
        let goesOn: Bool

        init(goesOn: Bool = true) {
            self.goesOn = goesOn
        }

        func hears(_ need: FeatureKeys.Need) -> Bool {
            told.append(need)
            return goesOn
        }
    }

    private let answers = KeychainAnswers()

    private func keys(_ secrets: ClosedSecrets, _ lock: Lock = Lock(isUnlocked: true)) -> FeatureKeys {
        FeatureKeys(secrets: secrets, answers: answers, keychain: lock.keychain) { Self.names }
    }

    @Test("open keys say nothing to the person and make macOS ask nothing") @MainActor
    func whenOpen_thenNothingIsAsked() async {
        let person = Person()
        #expect(await keys(ClosedSecrets([])).open(confirm: person.hears))
        #expect(person.told.isEmpty)
    }

    @Test("the person hears how often macOS will ask, and then it asks once for each key", arguments: [
        FakeKeyItems.Answer.once, .always
    ]) @MainActor
    func whenClosed_thenToldAndAskedOnce(answer: FakeKeyItems.Answer) async {
        let person = Person()
        let secrets = ClosedSecrets(Set(Self.names), answer: answer, answers: answers)

        #expect(await keys(secrets).open(confirm: person.hears))
        #expect(person.told == [.approval(times: 2)])
        #expect(secrets.asked == Self.names)
        #expect(await keys(secrets).open(confirm: person.hears))
        #expect(person.told.count == 1)
    }

    @Test("Not Now makes macOS ask nothing") @MainActor
    func whenNotNow_thenNothingIsAsked() async {
        let secrets = ClosedSecrets(Set(Self.names), answers: answers)
        #expect(await !keys(secrets).open(confirm: Person(goesOn: false).hears))
        #expect(secrets.asked.isEmpty)
    }

    @Test("a no ends it before the next key, and the button can be pressed again") @MainActor
    func whenRefused_thenItEnds() async {
        let secrets = ClosedSecrets(Set(Self.names), answer: .refused, answers: answers)
        for presses in 1...2 {
            let person = Person()
            #expect(await !keys(secrets).open(confirm: person.hears))
            #expect(person.told == [.approval(times: 2)])
            #expect(secrets.asked.count == presses)
        }
    }

    @Test("a locked keychain is a step of its own, before the keys") @MainActor
    func whenLocked_thenUnlockedFirst() async {
        let person = Person()
        let lock = Lock(isUnlocked: false)
        #expect(await keys(ClosedSecrets(["backupKey"], answers: answers), lock).open(confirm: person.hears))
        #expect(person.told == [.unlock, .approval(times: 1)])
        #expect(lock.unlocks == 1)

        let stays = Lock(isUnlocked: false, opens: false)
        let other = Person()
        let secrets = ClosedSecrets(Set(Self.names))
        #expect(await !keys(secrets, stays).open(confirm: other.hears))
        #expect(other.told == [.unlock])
        #expect(secrets.asked.isEmpty)
    }

    @Test("sync asks about its own keys, and about the sync key only when it is not in iCloud Keychain")
    func whenSyncKeysAreListed_thenOnlyItsOwn() {
        let id = AppIdentity.bundleID
        let stored = [
            "\(id).backupKey",
            "\(id).blobKey",
            "\(id).deviceID",
            "\(id).syncDeviceKeys",
            "\(id).syncKey.ab.1",
            "\(id).syncKey.ab.2",
            "\(id).syncKey.cd.7"
        ]

        #expect(FeatureKeys.syncAccounts(stored: stored, syncKey: nil) == ["\(id).syncDeviceKeys"])
        #expect(FeatureKeys.syncAccounts(stored: stored, syncKey: "\(id).syncKey.ab.2")
            == ["\(id).syncDeviceKeys", "\(id).syncKey.ab.2"])
    }

    @Test(
        "Always Allow leaves no copy of the key in memory, and turning the feature off drops one kept after Allow",
        arguments: [FakeKeyItems.Answer.once, .always]
    )
    func whenOpened_thenOnlyAllowIsRemembered(answer: FakeKeyItems.Answer) async {
        let account = "\(AppIdentity.bundleID).syncDeviceKeys"
        let service = AppIdentity.keychainService
        let secrets = ClosedSecrets([account], answer: answer, answers: answers)
        let keys = FeatureKeys(secrets: secrets, answers: answers, keychain: Lock(isUnlocked: true).keychain) {
            [account]
        }
        #expect(await keys.open { _ in true })
        #expect((answers.allowed(service: service, account: account) != nil) == (answer == .once))

        answers.remember(ClosedSecrets.data, service: service, account: "\(AppIdentity.bundleID).backupKey")
        FeatureKeys.forgetSync(answers: answers)
        #expect(answers.allowed(service: service, account: account) == nil)
        #expect(answers.allowed(service: service, account: "\(AppIdentity.bundleID).backupKey") != nil)
        FeatureKeys.forgetBackup(answers: answers)
        #expect(answers.allowed(service: service, account: "\(AppIdentity.bundleID).backupKey") == nil)
    }

    @Test("a key allowed for now is used until Pesto quits, and a new item replaces it")
    func whenAllowed_thenTheStoreGoesByIt() throws {
        let store = KeychainSecretStore(answers: answers)
        let service = "net.copypesto.tests.\(UUID())"
        defer { store.delete(service: service, account: "key") }

        answers.remember(ClosedSecrets.data, service: service, account: "key")
        #expect(try store.read(service: service, account: "key") == ClosedSecrets.data)
        store.delete(service: service, account: "key")
        #expect(try store.read(service: service, account: "key") == nil)
    }
}
