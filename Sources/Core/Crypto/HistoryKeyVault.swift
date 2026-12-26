// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation
import os
import Security
import Synchronization

/// The history's key for this process: which stored item it is, whether a new one may be made, and how it is replaced.
/// One lock holds all of it across the Keychain reads, so a second caller waits for the first. It is never held while
/// macOS has a question up: the main thread would wait for the person's answer.
final class HistoryKeyVault: Sendable {
    static let shared = HistoryKeyVault(items: .keychain)
    private static let logger = Logger(subsystem: AppIdentity.logSubsystem, category: "HistoryKey")

    private enum Phase {
        /// Nobody has compared the stored keys with the history yet, so none is used.
        case unsettled
        /// A key that is not there is an error and not a reason to make one: what it protected could never be read.
        case readOnly
        case open
    }

    private struct State {
        var key: SymmetricKey?
        var account = AppIdentity.blobKeyAccount
        var phase = Phase.open
        var startsNew = false
        /// Allowed by the person and tried: they do not open this history.
        var wrong: Set<HistoryKeySearch.Candidate> = []
    }

    private let items: HistoryKeyItems
    private let state = Mutex(State())

    init(items: HistoryKeyItems) {
        self.items = items
    }

    /// From launch until the history's key is found or known to be missing.
    func waitForSettling() {
        state.withLock { $0.phase = .unsettled }
    }

    func setMintingLocked(_ locked: Bool) {
        state.withLock { state in
            if !locked { state.phase = .open } else if state.phase == .open { state.phase = .readOnly }
        }
    }

    var holdsKey: Bool {
        state.withLock { state in
            if state.key != nil { return true }
            return switch items.read(own(state.account), false) {
            case .key, .closed: true
            case .unusable, .missing, .failed: false
            }
        }
    }

    func key(minting: Bool) throws -> SymmetricKey {
        try state.withLock { state in
            if let key = state.key { return key }
            guard state.phase != .unsettled else { throw BlobEncryption.Error.keyMissing }
            let account = state.account
            let mintingLocked = !minting || state.phase == .readOnly
            let key: SymmetricKey = switch try BlobEncryption.resolve(
                existing: stored(account), mintingLocked: mintingLocked
            ) {
            case let .use(existing):
                existing
            case .mint:
                try BlobEncryption.mintOrAdopt(
                    newKey: SymmetricKey(size: .bits256), add: { items.add(account, $0) },
                    load: { try stored(account).map(Self.bytes) }
                )
            }
            state.key = key
            return key
        }
    }

    /// Whether the history's key can be used, without macOS putting anything on screen. The one that opens the history
    /// is kept.
    func access(sample: HistoryKeySample) -> HistoryKeyAccess {
        // Asked before the lock is taken: the Keychain may answer late while macOS has a question up.
        let isLocked = items.isUnlocked() == false
        return state.withLock { state in
            if let key = state.key { return sample.opens(key) == false ? .opensNothing : .ready }
            if isLocked { return .locked }
            if state.startsNew { return .absent }
            switch search(sample, wrong: state.wrong) {
            case let .found(item, key):
                adopt(key, from: item, isLasting: item != items.legacy, &state)
                return .ready
            case .closed: return .needsApproval
            case let .failed(status): return .unavailable(status)
            case .noneOpens: return .opensNothing
            case .nothingStored: return .absent
            }
        }
    }

    /// Lets macOS ask for the keys that are still closed, newest first, until one opens the history. One no ends it.
    func ask(sample: HistoryKeySample) -> KeyApproval.Answer {
        switch access(sample: sample) {
        case .ready, .absent, .opensNothing: return .always
        case .locked, .unavailable: return .refused
        case .needsApproval: break
        }
        guard case let .closed(closed) = search(sample, wrong: state.withLock { $0.wrong }) else { return .refused }
        for item in closed {
            let key: SymmetricKey
            switch items.read(item, true) {
            case let .key(found) where sample.opens(found) != false: key = found
            case .key, .unusable:
                state.withLock { _ = $0.wrong.insert(item) }
                continue
            case .missing: continue
            case .closed, .failed: return .refused
            }
            var isLasting = item != items.legacy
            if case .closed = items.read(item, false) { isLasting = false }
            return state.withLock { adopt(key, from: item, isLasting: isLasting, &$0) } ? .always : .once
        }
        return .always
    }

    /// From here on this install's key is a new one; what is stored stays where it is.
    func startOver() throws {
        let account = try freeAccount()
        state.withLock { state in
            state = State()
            state.account = account
            state.startsNew = true
        }
    }

    /// Everything sealed before can no longer be opened by a key this Mac holds. An item macOS does not let Pesto
    /// change is outranked by a newer name, so it is never picked again.
    func rotate() throws {
        try state.withLock { state in
            let retired = state.key
            let new = SymmetricKey(size: .bits256)
            let account = state.account
            do {
                _ = try BlobEncryption.replaceKey(
                    newKey: new, update: { items.update(account, $0) }, add: { items.add(account, $0) }
                )
            } catch {
                guard items.canRename else { throw error }
                state.account = try store(new)
            }
            state.key = new
            state.startsNew = false
            try retire(retired, for: new, &state)
        }
    }

    private func retire(_ retired: SymmetricKey?, for new: SymmetricKey, _ state: inout State) throws {
        guard let legacy = items.legacy else { return }
        if let retired, case let .key(old) = items.read(legacy, false), old == retired { items.deleteLegacy() }
        let accounts = try items.accounts()
        let refused = HistoryKeyAccount.all(in: accounts).filter { $0 != state.account }.filter { account in
            let status = items.update(account, Self.bytes(new))
            if status != errSecSuccess { Self.logger.error("An older key item could not be replaced: \(status)") }
            return status != errSecSuccess
        }
        if HistoryKeyAccount.outranks(refused, state.account) { state.account = try store(new) }
    }

    private func search(
        _ sample: HistoryKeySample, wrong: Set<HistoryKeySearch.Candidate>
    )
    -> HistoryKeySearch.Outcome {
        do {
            let candidates = try HistoryKeyAccount.all(in: items.accounts()).map(own) + [items.legacy]
                .compactMap(\.self)
            return HistoryKeySearch.run(
                candidates, read: { wrong.contains($0) ? .unusable : items.read($0, false) }, opens: sample.opens
            )
        } catch let failure as KeychainSecretStore.Failure {
            return .failed(failure.status)
        } catch {
            return .failed(errSecInternalError)
        }
    }

    /// After a yes that covers only this time, and for the key of the old bundle ID, the same key is stored again as an
    /// item this copy of Pesto made, which macOS never asks about. Answers whether the next launch finds it by itself.
    @discardableResult
    private func adopt(
        _ key: SymmetricKey, from item: HistoryKeySearch.Candidate, isLasting: Bool, _ state: inout State
    )
    -> Bool {
        state.key = key
        if item != items.legacy { state.account = item.account }
        guard !isLasting else { return true }
        do {
            state.account = try store(key)
            return true
        } catch {
            Self.logger.error("The key could not be stored again: \(error.localizedDescription, privacy: .public)")
            return false
        }
    }

    /// Stores the key under a name of its own and answers with it, once it reads back the same.
    private func store(_ key: SymmetricKey) throws -> String {
        let account = try freeAccount()
        let status = items.add(account, Self.bytes(key))
        guard status == errSecSuccess else { throw BlobEncryption.Error.keychainAccessFailed(status) }
        guard try stored(account) == key else { throw BlobEncryption.Error.keyMissing }
        return account
    }

    private func freeAccount() throws -> String {
        guard let account = try HistoryKeyAccount.next(after: items.accounts()) else {
            throw BlobEncryption.Error.keychainAccessFailed(errSecDuplicateItem)
        }
        return account
    }

    private func stored(_ account: String) throws -> SymmetricKey? {
        switch items.read(own(account), false) {
        case let .key(key): key
        case .missing: nil
        case .closed: throw BlobEncryption.Error.keychainAccessFailed(errSecInteractionNotAllowed)
        case .unusable: throw BlobEncryption.Error.keychainAccessFailed(errSecDecode)
        case let .failed(status): throw BlobEncryption.Error.keychainAccessFailed(status)
        }
    }

    private func own(_ account: String) -> HistoryKeySearch.Candidate {
        .init(service: HistoryKeyItems.service, account: account)
    }

    private static func bytes(_ key: SymmetricKey) -> Data {
        key.withUnsafeBytes { Data($0) }
    }
}
