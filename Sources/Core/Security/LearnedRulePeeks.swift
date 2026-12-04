// SPDX-License-Identifier: MIT
import Foundation

/// What Show has put on the learned-rules list (ADR 0093), per rule. The History Lock empties it, and an answer that
/// arrives once the history is locked (the lock came while Face ID or Touch ID was asking) is dropped.
public struct LearnedRulePeeks: Equatable, Sendable {
    public enum Peeked: Equatable, Sendable {
        case text(String, clipID: UUID)
        case notInHistory
    }

    private var byRule: [String: Peeked] = [:]

    public init() {}

    public var isEmpty: Bool {
        byRule.isEmpty
    }

    public subscript(ruleID: String) -> Peeked? {
        byRule[ruleID]
    }

    public mutating func record(_ outcome: LearnedRulePeek.Outcome, for ruleID: String, historyLocked: Bool) {
        guard !historyLocked else {
            byRule = [:]
            return
        }
        switch outcome {
        case let .text(text, clipID): byRule[ruleID] = .text(text, clipID: clipID)
        case .notInHistory: byRule[ruleID] = .notInHistory
        case .notAuthenticated: break
        }
    }

    public mutating func hide(_ ruleID: String) {
        byRule[ruleID] = nil
    }

    public mutating func hideAll() {
        byRule = [:]
    }

    public mutating func keep(only ruleIDs: Set<String>) {
        byRule = byRule.filter { ruleIDs.contains($0.key) }
    }
}
