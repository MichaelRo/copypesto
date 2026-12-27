// SPDX-License-Identifier: MIT
import Foundation
import Security
import Synchronization
@testable import PestoCore

/// Keys that another copy of Pesto made: a silent read is refused, and one that may ask gets the person's answer.
final class ClosedSecrets: SecretStoring {
    static let data = Data("secret".utf8)

    private struct State {
        var closed: Set<String>
        var asked: [String] = []
    }

    private let state: Mutex<State>
    private let answer: FakeKeyItems.Answer
    private let answers: KeychainAnswers
    private let stored: any SecretStoring

    /// An account that ends like one of `closed` wants the person.
    init(
        _ closed: Set<String>, answer: FakeKeyItems.Answer = .once, answers: KeychainAnswers = KeychainAnswers(),
        stored: any SecretStoring = InMemorySecretStore()
    ) {
        state = Mutex(State(closed: closed))
        self.answer = answer
        self.answers = answers
        self.stored = stored
    }

    var asked: [String] {
        state.withLock { $0.asked }
    }

    func read(service: String, account: String) throws -> Data? {
        if let data = answers.allowed(service: service, account: account) { return data }
        let wasClosed = try state.withLock { state in
            guard let name = state.closed.first(where: account.hasSuffix) else { return false }
            guard KeychainQuestions.isAsking else {
                throw KeychainSecretStore.Failure(status: errSecInteractionNotAllowed)
            }
            state.asked.append(name)
            guard answer != .refused else { throw KeychainSecretStore.Failure(status: errSecAuthFailed) }
            if answer == .always { state.closed.remove(name) }
            return true
        }
        return try stored.read(service: service, account: account) ?? (wasClosed ? Self.data : nil)
    }

    func openAll() {
        state.withLock { $0.closed = [] }
    }

    func write(_ secret: Data, service: String, account: String) throws {
        try stored.write(secret, service: service, account: account)
    }

    func delete(service: String, account: String) {
        stored.delete(service: service, account: account)
    }
}
