// SPDX-License-Identifier: MIT
import Foundation

/// Which codes the scanner hands on (ADR 0121): nothing after one was used, and a refused code again only after a
/// pause, so a code held in view is neither refused every frame nor given up on while the other device's files arrive.
struct PairingScanGate {
    enum Outcome: Equatable {
        case used, refusedFirst, refusedAgain
    }

    static let retryAfter: TimeInterval = 2
    private let now: () -> Date
    private var refusedAt: [String: Date] = [:]
    private var isUsed = false

    init(now: @escaping () -> Date = Date.init) {
        self.now = now
    }

    func admits(_ text: String) -> Bool {
        guard !isUsed else { return false }
        guard let refused = refusedAt[text] else { return true }
        return now().timeIntervalSince(refused) >= Self.retryAfter
    }

    mutating func record(_ text: String, used: Bool) -> Outcome {
        if used {
            isUsed = true
            return .used
        }
        let again = refusedAt[text] != nil
        refusedAt[text] = now()
        return again ? .refusedAgain : .refusedFirst
    }
}
