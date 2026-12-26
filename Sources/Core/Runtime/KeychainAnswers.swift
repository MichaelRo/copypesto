// SPDX-License-Identifier: MIT
import Foundation
import Synchronization

/// What the person answered on the Keychain page about the keys that backup and sync read later. A yes for this time
/// only and a no both hold until Pesto quits, so macOS does not come back with the same question by itself.
public final class KeychainAnswers: Sendable {
    enum Answer: Equatable {
        case allowed(Data)
        case refused
    }

    public static let shared = KeychainAnswers()
    private let answers = Mutex<[String: Answer]>([:])

    func answer(service: String, account: String) -> Answer? {
        answers.withLock { $0[Self.key(service, account)] }
    }

    func remember(_ answer: Answer, service: String, account: String) {
        answers.withLock { $0[Self.key(service, account)] = answer }
    }

    /// The item was replaced or removed, so what was read from it no longer counts.
    func forget(service: String, account: String) {
        answers.withLock { $0[Self.key(service, account)] = nil }
    }

    private static func key(_ service: String, _ account: String) -> String {
        "\(service)/\(account)"
    }
}
