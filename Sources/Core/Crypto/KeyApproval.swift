// SPDX-License-Identifier: MIT
import Foundation

/// The page that comes before macOS's Keychain dialog: what it says at each point. Only the person's button leads to
/// a question, so the dialog never comes by itself, and never again after a no.
public struct KeyApproval: Equatable, Sendable {
    public enum Stage: Equatable, Sendable, CaseIterable {
        case willAsk
        /// The keychain was just unlocked with a password, and now the key wants its own yes.
        case oneMoreStep
        case locked
        /// The person closed macOS's unlock window.
        case stillLocked
        case unreachable
        case asking
        case unlocking
        case refused
        /// The person chose Allow and not Always Allow: it works now, and macOS asks again at the next launch.
        case openForNow
        case done
    }

    public enum Answer: Equatable, Sendable, CaseIterable {
        case always
        case once
        case refused
    }

    public enum Question: Equatable, Sendable {
        case unlock
        case key
    }

    public private(set) var stage: Stage

    public init(_ access: HistoryKeyAccess) {
        stage = Self.stage(for: access)
    }

    /// What macOS may be asked now, or nil while it is being asked or has nothing left to ask.
    public mutating func next(_ access: HistoryKeyAccess) -> Question? {
        guard isWaiting else { return nil }
        switch access {
        case .ready, .absent, .opensNothing:
            stage = .done
            return nil
        case .locked:
            stage = .unlocking
            return .unlock
        case .needsApproval:
            stage = .asking
            return .key
        case .unavailable:
            stage = .unreachable
            return nil
        }
    }

    public mutating func answered(_ answer: Answer) {
        guard stage == .asking else { return }
        stage = switch answer {
        case .always: .done
        case .once: .openForNow
        case .refused: .refused
        }
    }

    /// The keychain was unlocked, or not. An unlocked one may still want a yes for the key, which is a press of its
    /// own.
    public mutating func unlockEnded(_ access: HistoryKeyAccess) {
        guard stage == .unlocking else { return }
        stage = switch access {
        case .locked: .stillLocked
        case .needsApproval: .oneMoreStep
        default: Self.stage(for: access)
        }
    }

    public mutating func goOn() {
        if stage == .openForNow { stage = .done }
    }

    /// A silent look while the page waits: the keychain may be unlocked, or the key allowed, from somewhere else.
    public mutating func observe(_ access: HistoryKeyAccess) {
        guard isWaiting else { return }
        if [.refused, .oneMoreStep].contains(stage), access == .needsApproval { return }
        if stage == .stillLocked, access == .locked { return }
        stage = Self.stage(for: access)
    }

    private var isWaiting: Bool {
        switch stage {
        case .willAsk, .oneMoreStep, .locked, .stillLocked, .unreachable, .refused: true
        case .asking, .unlocking, .openForNow, .done: false
        }
    }

    private static func stage(for access: HistoryKeyAccess) -> Stage {
        switch access {
        case .ready, .absent, .opensNothing: .done
        case .needsApproval: .willAsk
        case .locked: .locked
        case .unavailable: .unreachable
        }
    }
}
