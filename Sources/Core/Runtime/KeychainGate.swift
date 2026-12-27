// SPDX-License-Identifier: MIT
import Foundation
import Synchronization

/// macOS has one switch for the whole process, so a silent call that is under way when a question begins could put up
/// a dialog of its own. The question waits for those calls to end, and new ones stay away until it is over.
final class KeychainGate: Sendable {
    private struct Calls {
        var questions = 0
        var silent = 0
        var waitingQuestions = 0
    }

    private let calls = Mutex(Calls())
    private let silentDrained = DispatchSemaphore(value: 0)
    private let setMayAsk: @Sendable (Bool) -> Void

    init(setMayAsk: @escaping @Sendable (Bool) -> Void) {
        self.setMayAsk = setMayAsk
        setMayAsk(false)
    }

    /// Runs `call`, or returns nil when it has to stay away: while someone else's question is up, or on a locked
    /// keychain. The lock state comes last: the Keychain may not answer until that question is closed.
    func touch<T>(isAsking: Bool, isUnlocked: () -> Bool?, _ call: () -> T) -> T? {
        if isAsking { return call() }
        let isAlone = calls.withLock { calls in
            guard calls.questions == 0 else { return false }
            calls.silent += 1
            return true
        }
        guard isAlone else { return nil }
        defer {
            let wakeCount = calls.withLock { calls -> Int in
                calls.silent -= 1
                guard calls.silent == 0, calls.waitingQuestions > 0 else { return 0 }
                let count = calls.waitingQuestions
                calls.waitingQuestions = 0
                return count
            }
            for _ in 0..<wakeCount {
                silentDrained.signal()
            }
        }
        return isUnlocked() == false ? nil : call()
    }

    /// A silent call never waits for the person, so this is short.
    func beginQuestion() {
        let needsWait = calls.withLock { calls -> Bool in
            calls.questions += 1
            if calls.silent == 0 {
                setMayAsk(true)
                return false
            }
            calls.waitingQuestions += 1
            return true
        }
        while needsWait {
            silentDrained.wait()
            let opened = calls.withLock { calls -> Bool in
                if calls.silent == 0 {
                    setMayAsk(true)
                    return true
                }
                calls.waitingQuestions += 1
                return false
            }
            if opened { return }
        }
    }

    func endQuestion() {
        calls.withLock { calls in
            calls.questions -= 1
            if calls.questions == 0 { setMayAsk(false) }
        }
    }
}
