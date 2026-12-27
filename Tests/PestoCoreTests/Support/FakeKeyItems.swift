// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation
import Security
import Synchronization
@testable import PestoCore

/// A login keychain as macOS behaves: an item of this copy opens and changes, one of another copy opens only with the
/// person's yes or not at all, and never changes.
final class FakeKeyItems: Sendable {
    enum Item: Equatable {
        case open(SymmetricKey)
        case closed(SymmetricKey)
        /// Readable without a question, made by another copy.
        case foreign(SymmetricKey)
        /// Of another app under one of Pesto's names, closed, and no key at all.
        case closedJunk

        var key: SymmetricKey? {
            switch self {
            case let .open(key), let .closed(key), let .foreign(key): key
            case .closedJunk: nil
            }
        }
    }

    enum Answer {
        case once, always, refused
    }

    private struct State {
        var items: [String: Item]
        var legacy: Item?
        var answer: Answer
        var asked: [String] = []
        var reads = 0
        var listStatus = errSecSuccess
        var addStatus = errSecSuccess
        var isUnlocked = true
    }

    private static let legacy = HistoryKeySearch.Candidate(service: "legacy", account: "key")
    private let state: Mutex<State>

    init(_ items: [String: Item], legacy: Item? = nil, answer: Answer = .once) {
        state = Mutex(State(items: items, legacy: legacy, answer: answer))
    }

    var answer: Answer {
        get { state.withLock { $0.answer } }
        set { state.withLock { $0.answer = newValue } }
    }

    var listStatus: OSStatus {
        get { state.withLock { $0.listStatus } }
        set { state.withLock { $0.listStatus = newValue } }
    }

    var addStatus: OSStatus {
        get { state.withLock { $0.addStatus } }
        set { state.withLock { $0.addStatus = newValue } }
    }

    var isUnlocked: Bool {
        get { state.withLock { $0.isUnlocked } }
        set { state.withLock { $0.isUnlocked = newValue } }
    }

    var asked: [String] {
        state.withLock { $0.asked }
    }

    var reads: Int {
        state.withLock { $0.reads }
    }

    var names: [String] {
        state.withLock { $0.items.keys.sorted() }
    }

    var keys: [SymmetricKey] {
        state.withLock { $0.items.values.compactMap(\.key) }
    }

    var hasLegacy: Bool {
        state.withLock { $0.legacy != nil }
    }

    func key(_ account: String) -> SymmetricKey? {
        state.withLock { $0.items[account]?.key }
    }

    var items: HistoryKeyItems {
        HistoryKeyItems(
            accounts: {
                try self.state.withLock {
                    guard $0.listStatus == errSecSuccess else {
                        throw KeychainSecretStore.Failure(status: $0.listStatus)
                    }
                    return $0.items.keys.sorted()
                }
            },
            read: { item, asking in self.state.withLock { Self.read(item, asking, &$0) } },
            add: { account, data in
                self.state.withLock {
                    guard $0.addStatus == errSecSuccess else { return $0.addStatus }
                    guard $0.items[account] == nil else { return errSecDuplicateItem }
                    $0.items[account] = .open(SymmetricKey(data: data))
                    return errSecSuccess
                }
            },
            update: { account, data in
                self.state.withLock {
                    switch $0.items[account] {
                    case nil: return errSecItemNotFound
                    case .open:
                        $0.items[account] = .open(SymmetricKey(data: data))
                        return errSecSuccess
                    case .closed, .foreign, .closedJunk: return errSecInvalidOwnerEdit
                    }
                }
            },
            legacy: Self.legacy,
            deleteLegacy: { self.state.withLock { $0.legacy = nil } },
            isUnlocked: { self.isUnlocked }
        )
    }

    private static func read(
        _ item: HistoryKeySearch.Candidate, _ asking: Bool, _ state: inout State
    )
    -> HistoryKeySearch.Read {
        state.reads += 1
        guard let found = item == legacy ? state.legacy : state.items[item.account] else { return .missing }
        let key: SymmetricKey?
        switch found {
        case let .open(open), let .foreign(open): return .key(open)
        case let .closed(closed): key = closed
        case .closedJunk: key = nil
        }
        guard asking else { return .closed }
        state.asked.append(item.account)
        switch state.answer {
        case .refused: return .closed
        case .once: return key.map(HistoryKeySearch.Read.key) ?? .unusable
        case .always:
            guard let key else { return .unusable }
            if item == legacy { state.legacy = .foreign(key) } else { state.items[item.account] = .foreign(key) }
            return .key(key)
        }
    }
}
