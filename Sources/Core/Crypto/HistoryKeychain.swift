// SPDX-License-Identifier: MIT
import Foundation

/// The Mac's way to the history's key at launch: look without asking, then ask once, when the person says so. Every
/// other key this install reads by itself is asked for in the same go, so macOS does not come back later with one of
/// those.
public struct HistoryKeychain: Sendable {
    private static let service = AppIdentity.keychainService
    private let sample: HistoryKeySample
    private let otherAccounts: @Sendable () -> [String]
    private let secrets: any SecretStoring
    private let answers: KeychainAnswers
    private let vault: HistoryKeyVault

    /// `otherAccounts` is asked for each time: which items are there is not known while the keychain is locked.
    public init(sample: HistoryKeySample, otherAccounts: @escaping @Sendable () -> [String]) {
        self.init(
            sample: sample, otherAccounts: otherAccounts, secrets: KeychainSecretStore(), answers: .shared,
            vault: .shared
        )
    }

    init(
        sample: HistoryKeySample, otherAccounts: @escaping @Sendable () -> [String], secrets: any SecretStoring,
        answers: KeychainAnswers, vault: HistoryKeyVault
    ) {
        self.sample = sample
        self.otherAccounts = otherAccounts
        self.secrets = secrets
        self.answers = answers
        self.vault = vault
    }

    public func access() -> HistoryKeyAccess {
        let access = vault.access(sample: sample)
        return access == .ready && !closedAccounts().isEmpty ? .needsApproval : access
    }

    /// For an install that holds no history yet: a key another copy of Pesto left opens nothing here, so nobody is
    /// asked about it, and it is left where it is.
    public func passOverLeftoverKey() throws {
        guard [.needsApproval, .opensNothing].contains(vault.access(sample: sample)) else { return }
        try vault.startOver()
    }

    public func unlock() {
        #if os(macOS)
        KeychainQuestions.unlock()
        #endif
    }

    /// A no to one of the other keys is remembered: the feature goes without it until the next launch, and macOS does
    /// not ask for it again in between.
    public func ask() -> KeyApproval.Answer {
        let answer = vault.ask(sample: sample)
        guard answer != .refused else { return .refused }
        let areLasting = closedAccounts().map(askForOther)
        return areLasting.contains(false) ? .once : answer
    }

    /// How many of the keys macOS will want a yes for, so the page can say that it asks more than once.
    public func questionCount() -> Int {
        closedAccounts().count + (vault.access(sample: sample) == .needsApproval ? 1 : 0)
    }

    /// Whether macOS will not ask about it at the next launch either. The device ID moves to the preferences.
    private func askForOther(_ account: String) -> Bool {
        do {
            let read = { try secrets.read(service: Self.service, account: account) }
            guard let data = try KeychainQuestions.asking(read) else { return true }
            let isLasting = account == AppIdentity.deviceIDAccount || !isClosed(account)
            answers.remember(.allowed(data), service: Self.service, account: account)
            return isLasting
        } catch {
            answers.remember(.refused, service: Self.service, account: account)
            return false
        }
    }

    /// The other keys macOS would ask about and the person has not answered for yet.
    private func closedAccounts() -> [String] {
        otherAccounts().filter { answers.answer(service: Self.service, account: $0) == nil && isClosed($0) }
    }

    private func isClosed(_ account: String) -> Bool {
        KeychainQuestions.silently {
            do {
                _ = try secrets.read(service: Self.service, account: account)
                return false
            } catch let failure as KeychainSecretStore.Failure {
                return KeychainQuestions.needsPerson(failure.status)
            } catch {
                return false
            }
        }
    }

    /// The other items this install reads by itself, given what is turned on. An item left from a feature that is off
    /// is never read, so nobody is asked about it.
    public static func accountsInUse(hasDeviceID: Bool, backsUp: Bool, syncs: Bool) -> [String] {
        do {
            return try accountsInUse(
                stored: KeychainSecretStore.accounts(service: service), hasDeviceID: hasDeviceID, backsUp: backsUp,
                syncs: syncs
            )
        } catch {
            return []
        }
    }

    static func accountsInUse(stored: [String], hasDeviceID: Bool, backsUp: Bool, syncs: Bool) -> [String] {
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
}
