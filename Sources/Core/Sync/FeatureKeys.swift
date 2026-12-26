// SPDX-License-Identifier: MIT
import Foundation

/// The keys that backup or sync read by themselves. macOS never asks for one on its own: a key that wants the person's
/// yes leaves that feature paused, and only a button of that feature lets macOS ask (ADR 0002).
public struct FeatureKeys: Sendable {
    /// What macOS will ask for next, so the person hears it first.
    public enum Need: Equatable, Sendable {
        case nothing
        case unlock
        case approval(times: Int)
    }

    struct LoginKeychain {
        var isUnlocked: @Sendable () -> Bool? = { KeychainQuestions.isUnlocked }
        var unlock: @Sendable () -> Void = { KeychainQuestions.unlock() }
    }

    public static let none = FeatureKeys { [] }
    private static let service = AppIdentity.keychainService

    private let secrets: any SecretStoring
    private let answers: KeychainAnswers
    private let keychain: LoginKeychain
    private let accounts: @Sendable () throws -> [String]

    init(
        secrets: any SecretStoring = KeychainSecretStore(), answers: KeychainAnswers = .shared,
        keychain: LoginKeychain = LoginKeychain(), accounts: @escaping @Sendable () throws -> [String]
    ) {
        self.secrets = secrets
        self.answers = answers
        self.keychain = keychain
        self.accounts = accounts
    }

    public static func backup(mode: LaunchMode = .current) -> FeatureKeys {
        guard mode.usesSystemIntegrations else { return .none }
        return FeatureKeys { ["\(AppIdentity.bundleID).backupKey"] }
    }

    public static func sync(mode: LaunchMode = .current) -> FeatureKeys {
        guard mode.usesSystemIntegrations else { return .none }
        return FeatureKeys {
            try syncAccounts(
                stored: KeychainSecretStore.accounts(service: service), keyIsInICloud: SyncEntitlement.isPresent
            )
        }
    }

    /// The sync key itself is an item of the login keychain only in a build without iCloud Keychain.
    static func syncAccounts(stored: [String], keyIsInICloud: Bool) -> [String] {
        let deviceKeys = ["\(AppIdentity.bundleID).syncDeviceKeys", AppIdentity.syncDevicePQKeysAccount]
        return stored.filter { account in
            deviceKeys.contains(account) || !keyIsInICloud && account.hasPrefix("\(AppIdentity.bundleID).syncKey.")
        }
    }

    /// Opens every key, telling the person before each time macOS asks. An unlocked keychain may still want a yes for
    /// a key, and that is a step of its own. The first no ends it.
    public func open(confirm: @MainActor (Need) async -> Bool) async -> Bool {
        for _ in 0..<2 {
            let need = await Self.offMain(look)
            guard need != .nothing else { return true }
            guard await confirm(need), await Self.offMain({ ask(need) }) else { return false }
        }
        return await Self.offMain(look) == .nothing
    }

    /// Never makes macOS ask.
    private func look() -> Need {
        if keychain.isUnlocked() == false { return .unlock }
        let closed = closedAccounts().count
        return closed == 0 ? .nothing : .approval(times: closed)
    }

    private func ask(_ need: Need) -> Bool {
        switch need {
        case .nothing: return true
        case .unlock:
            keychain.unlock()
            return keychain.isUnlocked() != false
        case .approval:
            return closedAccounts().allSatisfy(approve)
        }
    }

    /// Kept until Pesto quits: after Allow, and not Always Allow, the next read would be refused.
    private func approve(_ account: String) -> Bool {
        do {
            let data = try KeychainQuestions.asking { try secrets.read(service: Self.service, account: account) }
            if let data { answers.remember(data, service: Self.service, account: account) }
            return true
        } catch {
            return false
        }
    }

    private func closedAccounts() -> [String] {
        let stored: [String]
        do { stored = try accounts() } catch { return [] }
        return stored.filter { account in
            do {
                _ = try secrets.read(service: Self.service, account: account)
                return false
            } catch {
                return (error as? KeychainSecretStore.Failure)?.needsPerson == true
            }
        }
    }

    @concurrent
    private static func offMain<T: Sendable>(_ work: @Sendable () -> T) async -> T {
        work()
    }
}
