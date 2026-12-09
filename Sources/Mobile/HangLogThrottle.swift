// SPDX-License-Identifier: MIT
import Foundation

/// One hang line per interval: a busy main thread stalls several times a second, and each line was also appended to a
/// file on the main thread.
struct HangLogThrottle {
    let interval: Duration
    private var lastLogged: ContinuousClock.Instant?
    private var skipped = 0

    init(interval: Duration) {
        self.interval = interval
    }

    /// The number of lines skipped since the last one when this one may be logged, nil when it is skipped.
    mutating func admit(at now: ContinuousClock.Instant) -> Int? {
        if let lastLogged, now - lastLogged < interval {
            skipped += 1
            return nil
        }
        lastLogged = now
        defer { skipped = 0 }
        return skipped
    }

    static func appends(toFileOfSize size: Int, cap: Int) -> Bool {
        size < cap
    }
}
