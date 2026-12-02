// SPDX-License-Identifier: MIT
import Foundation

/// The key Pesto presses in the target app after each clip of a paste stack (ADR 0087), so the next ⌘V lands in the
/// next field (Tab) or row (Return).
public enum StackAdvanceKey: String, CaseIterable, Sendable {
    case none
    case tab
    case `return`

    /// ANSI virtual key codes; Tab and Return sit in the same place on every layout.
    public var keyCode: UInt16? {
        switch self {
        case .none: nil
        case .tab: 0x30
        case .return: 0x24
        }
    }

    /// Never after the last clip: a Return there could send a form or a message the person is not done with.
    public func shouldPress(isLastItem: Bool, canPostEvents: Bool) -> Bool {
        self != .none && !isLastItem && canPostEvents
    }

    /// Waits until ⌘ is up. The person's own ⌘V is still held when the paste is seen, and a Tab posted then would reach
    /// the app as ⌘Tab. False when ⌘ is still held after `timeout` or the wait is cancelled: nothing is pressed then.
    public static func waitForCommandRelease(
        commandHeld: @Sendable () -> Bool,
        poll: Duration = .milliseconds(10),
        timeout: Duration = .seconds(1)
    ) async
    -> Bool {
        let clock = ContinuousClock()
        let deadline = clock.now.advanced(by: timeout)
        while !Task.isCancelled {
            if !commandHeld() { return true }
            guard clock.now < deadline else { return false }
            do {
                try await Task.sleep(for: poll)
            } catch {
                return false
            }
        }
        return false
    }
}
