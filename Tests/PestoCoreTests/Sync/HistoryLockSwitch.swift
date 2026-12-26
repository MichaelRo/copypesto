// SPDX-License-Identifier: MIT

@MainActor
final class HistoryLockSwitch {
    var isOn = false
    /// Turns the lock on once it was asked this many times, as when the timeout passes in the middle of an action.
    var locksAfterChecks: Int?

    func check() -> Bool {
        if let left = locksAfterChecks {
            if left == 0 { isOn = true }
            locksAfterChecks = left == 0 ? nil : left - 1
        }
        return isOn
    }
}
