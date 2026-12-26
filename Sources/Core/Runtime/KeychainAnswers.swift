// SPDX-License-Identifier: MIT
import Foundation
import Synchronization

/// The keys the person let Pesto read for this time only. They hold until Pesto quits, so macOS does not have to ask
/// for the same key again.
public final class KeychainAnswers: Sendable {
    public static let shared = KeychainAnswers()
    private let allowed = Mutex<[String: Data]>([:])

    func allowed(service: String, account: String) -> Data? {
        allowed.withLock { $0[Self.key(service, account)] }
    }

    func remember(_ data: Data, service: String, account: String) {
        allowed.withLock { $0[Self.key(service, account)] = data }
    }

    /// The item was replaced or removed, so what was read from it no longer counts.
    func forget(service: String, account: String) {
        allowed.withLock { $0[Self.key(service, account)] = nil }
    }

    private static func key(_ service: String, _ account: String) -> String {
        "\(service)/\(account)"
    }
}
